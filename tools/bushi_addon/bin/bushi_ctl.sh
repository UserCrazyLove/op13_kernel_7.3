#!/system/bin/sh
# 7.3 Kernel Add-on Unified Control Backend (bushi_ctl.sh)
# Provides JSON API for KernelSU WebUI and background SVOOC/PLC thermal guard.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MODDIR="$(cd "$SCRIPT_DIR/.." && pwd)"
. "$SCRIPT_DIR/common.sh" || exit 1
SVOOC_CONF="$MODDIR/bushi_svooc.conf"
THERMAL_CONF="$MODDIR/bushi_thermal.conf"
MEMCOMP_CONF="$MODDIR/bushi_memcomp.conf"
DATA_DIR="$MODDIR/data"
SESS_DIR="$DATA_DIR/sessions"
CVCHG_DIR="$MODDIR/cvchg"
WALT_STATE="$DATA_DIR/.walt_state"
WALT_RESTORE_INFO="$DATA_DIR/.walt_last_restore"
WALT_LOCK_DIR="$DATA_DIR/.walt_lock"
WALT_LOCK_FILE="$DATA_DIR/.walt.lock"
WALT_LOCK_MODE=""
WALT_LOCK_OWNER=""
UFS_STATE="$DATA_DIR/.ufs_state"
UFS_RESTORE_INFO="$DATA_DIR/.ufs_last_restore"
UFS_LOCK_DIR="$DATA_DIR/.ufs_lock"
UFS_LOCK_FILE="$DATA_DIR/.ufs.lock"
UFS_LOCK_MODE=""
UFS_LOCK_OWNER=""
CURR_UNIT_CACHE="$DATA_DIR/.curr_unit"
SVOOC_DAEMON_CLEANED=0

# Migrated files are data, never shell programs.
read_settings() {
	local file="$1" key value
	shift
	[ -r "$file" ] || return 0
	while IFS='=' read -r key value; do
		case "$value" in ''|*[!0-9]*|0?*) continue ;; esac
		case " $* " in *" $key "*) export "$key=$value" ;; esac
	done < "$file"
}

wr() {
	[ -w "$1" ] && printf '%s\n' "$2" 2>/dev/null > "$1"
}

CR="$(printf '\r')"
NL='
'

rd() {
	[ -r "$1" ] || return 0
	local v=""
	case "$1" in
		# mksh `read` reads 1 byte at a time and hits sysctl.c EOF after byte 1 on /proc/sys/*.
		/proc/*)
			v="$(cat "$1" 2>/dev/null)" ;;
		*)
			IFS= read -r v < "$1" 2>/dev/null || [ -n "$v" ] || return 0 ;;
	esac
	case "$v" in
		*"$CR"*|*"$NL"*) v="$(printf '%s' "$v" | tr -d '\r\n')" ;;
	esac
	printf '%s' "$v"
}

json_esc() {
	case "$1" in
		*[\"\\]*|*"$NL"*|*"$CR"*) printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\r\n' '  ' ;;
		*) printf '%s' "$1" ;;
	esac
}

find_shell_back_emul() {
	local tz t
	for tz in /sys/class/thermal/thermal_zone*; do
		[ -r "$tz/type" ] || continue
		t="$(cat "$tz/type" 2>/dev/null)"
		if [ "$t" = "shell_back" ]; then
			echo "$tz/emul_temp"
			return 0
		fi
	done
	return 1
}

is_uint() {
	case "$1" in ''|*[!0-9]*) return 1 ;; *) return 0 ;; esac
}

is_signed_int() {
	case "$1" in
		''|'-') return 1 ;;
		-*) case "${1#-}" in ''|*[!0-9]*) return 1 ;; esac ;;
		*)  case "$1" in *[!0-9]*) return 1 ;; esac ;;
	esac
	return 0
}

json_uint_or_null() {
	if is_uint "$1"; then
		printf '%s' "$1"
	else
		printf 'null'
	fi
}

json_int_or_null() {
	if is_signed_int "$1"; then
		printf '%s' "$1"
	else
		printf 'null'
	fi
}

sys_boot_id() {
	local bid
	bid="$(rd /proc/sys/kernel/random/boot_id)"
	if [ -n "$bid" ]; then
		printf '%s' "$bid"
		return 0
	fi
	bid="$(awk '/^btime / {print $2; exit}' /proc/stat 2>/dev/null)"
	printf '%s' "${bid:-unknown}"
}

# Read Linux /sys/class/thermal/thermal_zone*/temp (millidegrees C per kernel ABI) -> deci-C (0.1 C).
# Rejects disabled zones, unreadable/non-numeric reads, known error sentinels, and out-of-range values.
tz_read_deci() {
	local path="$1" min_mc="$2" max_mc="$3" rej_zero="${4:-1}"
	local dir mode raw
	[ -n "$path" ] && [ -r "$path" ] || return 1
	dir="${path%/temp}"
	if [ -r "$dir/mode" ]; then
		mode="$(rd "$dir/mode")"
		[ "$mode" = "disabled" ] && return 1
	fi
	raw="$(rd "$path")"
	is_signed_int "$raw" || return 1
	[ "$rej_zero" = "1" ] && [ "$raw" -eq 0 ] && return 1
	case "$raw" in
		-19|-22|-400|-1023|-40960|-40000|-273000|-274000) return 1 ;;
	esac
	if [ "$raw" -lt "$min_mc" ] || [ "$raw" -gt "$max_mc" ]; then
		return 1
	fi
	if [ "$raw" -ge 0 ]; then
		echo $(( (raw + 50) / 100 ))
	else
		echo $(( (raw - 50) / 100 ))
	fi
	return 0
}

# Read /sys/class/power_supply/battery/temp (tenths of C) with safe bounds [-20.0 C, 100.0 C].
psy_batt_temp_deci() {
	local raw
	raw="$(rd /sys/class/power_supply/battery/temp)"
	is_signed_int "$raw" || return 1
	case "$raw" in
		-400|-1023|-40960) return 1 ;;
	esac
	if [ "$raw" -lt -200 ] || [ "$raw" -gt 1000 ]; then
		return 1
	fi
	echo "$raw"
	return 0
}

# Read /sys/class/power_supply/battery/current_now and normalize to mA.
# Latch uA mode for this boot once a value outside [-25000, 25000] is seen,
# so subsequent low trickle/bypass currents are still converted from uA to mA.
psy_batt_current_ma() {
	local raw bid cache_bid="" cache_unit="" unit="ma" tmp
	raw="$(rd /sys/class/power_supply/battery/current_now)"
	is_signed_int "$raw" || { echo 0; return 0; }
	bid="$(sys_boot_id)"
	if [ -r "$CURR_UNIT_CACHE" ]; then
		read -r cache_bid cache_unit < "$CURR_UNIT_CACHE" 2>/dev/null || true
		[ "$cache_bid" = "$bid" ] && [ "$cache_unit" = "ua" ] && unit="ua"
	fi
	if [ "$raw" -gt 25000 ] || [ "$raw" -lt -25000 ]; then
		if [ "$unit" != "ua" ]; then
			unit="ua"
			mkdir -p "$DATA_DIR" 2>/dev/null || true
			tmp="$CURR_UNIT_CACHE.tmp.$$"
			if printf '%s %s\n' "$bid" "ua" > "$tmp" 2>/dev/null; then
				mv -f "$tmp" "$CURR_UNIT_CACHE" 2>/dev/null || rm -f "$tmp" 2>/dev/null
			else
				rm -f "$tmp" 2>/dev/null
			fi
		fi
	fi
	if [ "$unit" = "ua" ]; then
		if [ "$raw" -ge 0 ]; then
			echo $(( (raw + 500) / 1000 ))
		else
			echo $(( (raw - 500) / 1000 ))
		fi
	else
		echo "$raw"
	fi
}

# On-demand display fallback for skin/shell temperature when horae shell_front/frame/back
# all read 0 or invalid. Requires `timeout` to prevent blocking; parses ONLY
# "Current temperatures from HAL:" from `dumpsys thermalservice` (never "Cached temperatures:").
read_skin_hal_deci() {
	command -v timeout >/dev/null 2>&1 && command -v dumpsys >/dev/null 2>&1 || return 1
	local out val
	out="$(timeout 1 dumpsys thermalservice 2>/dev/null)" || return 1
	[ -n "$out" ] || return 1
	val="$(printf '%s\n' "$out" | awk '
		/Current temperatures from HAL:/ { in_hal=1; next }
		in_hal && /Cached temperatures:/ { exit }
		in_hal && !/^[ \t]/ && NF > 0 { exit }
		in_hal && /Temperature\{/ && /mType=3([,} ]|$)/ {
			if (match($0, /mValue=-?[0-9]+(\.[0-9]+)?/)) {
				v = substr($0, RSTART + 7, RLENGTH - 7) + 0
				if (v > 0.5 && v <= 90.0) {
					d = int(v * 10 + 0.5)
					if ($0 ~ /mName=(skin|SKIN|virtual-skin|shell)([,} ]|$)/) {
						pref = d; has_pref = 1; exit
					}
					if (!has_any) { any = d; has_any = 1 }
				}
			}
		}
		END {
			if (has_pref) print pref
			else if (has_any) print any
			else exit 1
		}
	' 2>/dev/null)" || return 1
	is_signed_int "$val" || return 1
	if [ "$val" -lt 5 ] || [ "$val" -gt 900 ]; then
		return 1
	fi
	echo "$val"
	return 0
}

# Scan and cache thermal zone paths for this boot using one awk process (never caches temps).
tz_load_paths() {
	local tz_cache="$DATA_DIR/.tz_cache"
	local want_hdr="V2:$(sys_boot_id)"
	local hdr=""
	TZ_BATT=""; TZ_SHELL_BACK=""; TZ_SHELL_FRAME=""; TZ_SHELL_FRONT=""
	TZ_BTB=""; TZ_CPUS=""
	if [ -r "$tz_cache" ]; then
		{
			IFS= read -r hdr
			IFS= read -r TZ_BATT
			IFS= read -r TZ_SHELL_BACK
			IFS= read -r TZ_SHELL_FRAME
			IFS= read -r TZ_SHELL_FRONT
			IFS= read -r TZ_BTB
			IFS= read -r TZ_CPUS
		} < "$tz_cache"
	fi
	local need_scan=0
	[ "$hdr" = "$want_hdr" ] || need_scan=1
	[ -n "$TZ_CPUS" ] && [ -n "$TZ_BATT" ] || need_scan=1
	[ -n "$TZ_SHELL_BACK" ] || [ -n "$TZ_SHELL_FRAME" ] || [ -n "$TZ_SHELL_FRONT" ] || need_scan=1
	if [ "$need_scan" -eq 0 ] && [ -n "$TZ_BATT" ] && [ ! -r "$TZ_BATT" ]; then
		need_scan=1
	fi
	if [ "$need_scan" -eq 1 ]; then
		TZ_BATT=""; TZ_SHELL_BACK=""; TZ_SHELL_FRAME=""; TZ_SHELL_FRONT=""
		TZ_BTB=""; TZ_CPUS=""
		local tz scanned=""
		set --
		for tz in /sys/class/thermal/thermal_zone*; do
			[ -r "$tz/type" ] && [ -r "$tz/temp" ] && set -- "$@" "$tz/type"
		done
		if [ "$#" -gt 0 ]; then
			scanned="$(awk '
				BEGIN {
					for (i = 1; i < ARGC; i++) {
						f = ARGV[i]
						r = (getline t < f)
						close(f)
						if (r <= 0) continue
						gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", t)
						if (t == "") continue
						p = f; sub(/\/type$/, "/temp", p)
						if (t == "battery" && batt == "") batt = p
						else if (t == "shell_back" && sb == "") sb = p
						else if (t == "shell_frame" && sf == "") sf = p
						else if (t == "shell_front" && sfr == "") sfr = p
						else if (index(t, "btb") > 0 && t !~ /^sys-therm/ && t !~ /^PhoneTemp/) {
							btb = (btb == "" ? p : btb " " p)
						} else if (t ~ /^(cpu-0-|cpu-1-|cpuss-|gpuss-)/ && t !~ /-(step|crit|hyst|max|avg|vts)$/) {
							cpus = (cpus == "" ? p : cpus " " p)
						}
					}
					printf "%s\n%s\n%s\n%s\n%s\n%s\n", batt, sb, sf, sfr, btb, cpus
					exit
				}
			' "$@" 2>/dev/null)" || scanned=""
			if [ -n "$scanned" ]; then
				{
					IFS= read -r TZ_BATT
					IFS= read -r TZ_SHELL_BACK
					IFS= read -r TZ_SHELL_FRAME
					IFS= read -r TZ_SHELL_FRONT
					IFS= read -r TZ_BTB
					IFS= read -r TZ_CPUS
				} <<EOF
$scanned
EOF
			fi
		fi
		mkdir -p "$DATA_DIR" 2>/dev/null
		local tz_tmp="$tz_cache.tmp.$$"
		if printf '%s\n%s\n%s\n%s\n%s\n%s\n%s\n' \
			"$want_hdr" "$TZ_BATT" "$TZ_SHELL_BACK" "$TZ_SHELL_FRAME" "$TZ_SHELL_FRONT" "$TZ_BTB" "$TZ_CPUS" \
			> "$tz_tmp" 2>/dev/null; then
			mv -f "$tz_tmp" "$tz_cache" 2>/dev/null || rm -f "$tz_tmp" 2>/dev/null
		else
			rm -f "$tz_tmp" 2>/dev/null
		fi
	fi
}

# Single-awk live temperature collector (avoids per-sensor cat/tr forks; safe against -ENODATA).
collect_temps_batch() {
	tz_load_paths
	T_BATT=""; T_BATT_SRC="none"
	T_SHELL=""; T_SHELL_SRC="none"
	T_BTB=""; T_BTB_SRC="none"
	T_HOT=""; T_HOT_SRC="none"
	local out
	out="$(awk \
		-v tz_batt="$TZ_BATT" \
		-v tz_sb="$TZ_SHELL_BACK" \
		-v tz_sf="$TZ_SHELL_FRAME" \
		-v tz_sfr="$TZ_SHELL_FRONT" \
		-v tz_btb="$TZ_BTB" \
		-v tz_cpus="$TZ_CPUS" \
		'
		function read1(p,   r, s) {
			if (p == "") return ""
			r = (getline s < p)
			close(p)
			if (r <= 0) return ""
			gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", s)
			return s
		}
		function tz_deci(p, min_mc, max_mc, rej_zero,   mp, m, s, v) {
			if (p == "") return "N"
			mp = p; sub(/\/temp$/, "/mode", mp)
			m = read1(mp)
			if (m == "disabled") return "N"
			s = read1(p)
			if (s !~ /^-?[0-9]+$/) return "N"
			v = s + 0
			if (rej_zero && v == 0) return "N"
			if (v == -19 || v == -22 || v == -400 || v == -1023 || v == -40960 || v == -40000 || v == -273000 || v == -274000) return "N"
			if (v < min_mc || v > max_mc) return "N"
			return (v >= 0) ? int((v + 50) / 100) : int((v - 50) / 100)
		}
		function psy_batt(p,   s, v) {
			s = read1(p)
			if (s !~ /^-?[0-9]+$/) return "N"
			v = s + 0
			if (v == -400 || v == -1023 || v == -40960) return "N"
			if (v < -200 || v > 1000) return "N"
			return v
		}
		BEGIN {
			bt = psy_batt("/sys/class/power_supply/battery/temp")
			if (bt != "N") {
				bt_src = "power_supply"
			} else {
				bt = tz_deci(tz_batt, -20000, 100000, 0)
				bt_src = (bt != "N") ? "thermal_zone" : "none"
			}

			st = tz_deci(tz_sb, 1000, 90000, 1)
			if (st != "N") st_src = "shell_back"
			else {
				st = tz_deci(tz_sf, 1000, 90000, 1)
				if (st != "N") st_src = "shell_frame"
				else {
					st = tz_deci(tz_sfr, 1000, 90000, 1)
					st_src = (st != "N") ? "shell_front" : "none"
				}
			}

			btb = "N"; btb_src = "none"
			n = split(tz_btb, arr, " ")
			for (i = 1; i <= n; i++) {
				d = tz_deci(arr[i], -10000, 110000, 1)
				if (d != "N" && (btb == "N" || (d + 0) > (btb + 0))) {
					btb = d; btb_src = "thermal_zone"
				}
			}

			hot = "N"; hot_src = "none"
			n = split(tz_cpus, arr, " ")
			for (i = 1; i <= n; i++) {
				d = tz_deci(arr[i], 1000, 125000, 1)
				if (d != "N" && (hot == "N" || (d + 0) > (hot + 0))) {
					hot = d; hot_src = "live_tz"
				}
			}

			printf "%s %s %s %s %s %s %s %s\n", bt, bt_src, st, st_src, btb, btb_src, hot, hot_src
			exit
		}
	' 2>/dev/null)" || return 0
	[ -n "$out" ] || return 0
	read -r T_BATT T_BATT_SRC T_SHELL T_SHELL_SRC T_BTB T_BTB_SRC T_HOT T_HOT_SRC <<EOF
$out
EOF
	[ "$T_BATT" = "N" ] && T_BATT=""
	[ "$T_SHELL" = "N" ] && T_SHELL=""
	[ "$T_BTB" = "N" ] && T_BTB=""
	[ "$T_HOT" = "N" ] && T_HOT=""
}

# ---- Deep Sleep Sync & Hardware Sleep Telemetry (read-only; fixed 7+6=13 denominator; AOSD-only hw sleep) ----
DS_REG_DEVS="16500000.rsc:drv@2:rpmh-regulator-cxlvl 16500000.rsc:drv@2:rpmh-regulator-mxlvl 16500000.rsc:drv@2:rpmh-regulator-mmcxlvl 16500000.rsc:drv@2:rpmh-regulator-ldog3 16500000.rsc:drv@2:rpmh-regulator-ldoi3 16500000.rsc:drv@2:rpmh-regulator-ldob12 16500000.rsc:drv@2:rpmh-regulator-ldob13"
DS_BUS_DEVS="1600000.interconnect 16e0000.interconnect 24100000.interconnect soc:interconnect@0 soc:interconnect@1 100000.clock-controller"

deep_sleep_collect_status() {
	DS_SYNC_ENABLED=0
	boot_flag DEEP_SLEEP_SYNC && DS_SYNC_ENABLED=1

	DS_REG_TOTAL=7; DS_REG_OK=0; DS_REG_UNSYNCED=0; DS_REG_MISSING=7
	DS_BUS_TOTAL=6; DS_BUS_OK=0; DS_BUS_UNSYNCED=0; DS_BUS_MISSING=6
	DS_SYNC_TOTAL=13; DS_SYNC_OK=0; DS_SYNC_UNSYNCED=0; DS_SYNC_MISSING=13

	DS_UART_PRESENT=0; DS_UART_BOUND=0
	if [ -d /sys/bus/platform/devices/a9c000.qcom,qup_uart ]; then
		DS_UART_PRESENT=1
		[ -e /sys/bus/platform/devices/a9c000.qcom,qup_uart/driver ] && DS_UART_BOUND=1
	fi

	DS_SUSP_OK_AVAIL=0; DS_SUSP_OK=""
	DS_SUSP_FAIL_AVAIL=0; DS_SUSP_FAIL=""
	DS_LAST_FAIL_DEV=""; DS_LAST_FAIL_ERRNO=""; DS_LAST_FAIL_STEP=""
	DS_AOSD_AVAIL=0; DS_AOSD_CNT=""; DS_AOSD_MS=""; DS_AOSD_SRC="none"
	DS_CXSD_AVAIL=0; DS_CXSD_CNT=""; DS_CXSD_MS=""; DS_CXSD_SRC="none"

	local out
	out="$(awk -v reg_list="$DS_REG_DEVS" -v bus_list="$DS_BUS_DEVS" '
		function read1(p,   r, s) {
			r = (getline s < p)
			close(p)
			if (r <= 0) return "__MISSING__"
			gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", s)
			return s
		}
		function hex2dec(s,   i, c, v, n) {
			s = tolower(s)
			if (s == "") return -1
			n = 0
			for (i = 1; i <= length(s); i++) {
				c = substr(s, i, 1)
				v = index("0123456789abcdef", c) - 1
				if (v < 0) return -1
				n = n * 16 + v
			}
			return n
		}
		function read_qcom_stat(p, res,   line, got_c, got_t, c, t) {
			got_c = 0; got_t = 0
			while ((getline line < p) > 0) {
				gsub(/\r$/, "", line)
				if (line ~ /^Count:[ \t]+[0-9]+$/) {
					sub(/^Count:[ \t]+/, "", line)
					c = line + 0; got_c = 1
				} else if (line ~ /^Accumulated Duration:[ \t]+[0-9]+$/) {
					sub(/^Accumulated Duration:[ \t]+/, "", line)
					t = line + 0; got_t = 1
				}
			}
			close(p)
			if (got_c && got_t) {
				res["cnt"] = sprintf("%.0f", c)
				res["ms"] = sprintf("%.0f", int(t / 19200))
				return 1
			}
			return 0
		}
		BEGIN {
			reg_ok = 0; reg_un = 0; reg_miss = 0
			n = split(reg_list, a, " ")
			for (i = 1; i <= n; i++) {
				v = read1("/sys/bus/platform/devices/" a[i] "/state_synced")
				if (v == "__MISSING__") reg_miss++
				else if (v == "1") reg_ok++
				else reg_un++
			}
			bus_ok = 0; bus_un = 0; bus_miss = 0
			n = split(bus_list, b, " ")
			for (i = 1; i <= n; i++) {
				v = read1("/sys/bus/platform/devices/" b[i] "/state_synced")
				if (v == "__MISSING__") bus_miss++
				else if (v == "1") bus_ok++
				else bus_un++
			}

			so = read1("/sys/power/suspend_stats/success")
			if (so ~ /^[0-9]+$/) { so_ok = 1 } else { so_ok = 0; so = "N" }
			sf = read1("/sys/power/suspend_stats/fail")
			if (sf ~ /^[0-9]+$/) { sf_ok = 1 } else { sf_ok = 0; sf = "N" }

			aosd_ok = 0; aosd_c = "N"; aosd_m = "N"; aosd_src = "none"
			cxsd_ok = 0; cxsd_c = "N"; cxsd_m = "N"; cxsd_src = "none"
			p = "/sys/module/oplus_rpmh_statics/soc_sleep/oplus_rpmh_stats"
			while ((getline line < p) > 0) {
				nf = split(line, f, ":")
				if (nf < 3) continue
				k = f[1]; gsub(/[ \t\r\n]/, "", k)
				hc = f[2]; gsub(/[ \t\r\n]/, "", hc)
				hm = f[3]; gsub(/[ \t\r\n]/, "", hm)
				if (k == "vlow" && !aosd_ok) {
					c = hex2dec(hc); m = hex2dec(hm)
					if (c >= 0 && m >= 0) {
						aosd_ok = 1; aosd_c = sprintf("%.0f", c); aosd_m = sprintf("%.0f", m); aosd_src = "oplus_rpmh_statics"
					}
				} else if (k == "vmin" && !cxsd_ok) {
					c = hex2dec(hc); m = hex2dec(hm)
					if (c >= 0 && m >= 0) {
						cxsd_ok = 1; cxsd_c = sprintf("%.0f", c); cxsd_m = sprintf("%.0f", m); cxsd_src = "oplus_rpmh_statics"
					}
				}
			}
			close(p)

			if (!aosd_ok && read_qcom_stat("/sys/kernel/debug/qcom_stats/aosd", qa)) {
				aosd_ok = 1; aosd_c = qa["cnt"]; aosd_m = qa["ms"]; aosd_src = "qcom_stats"
			}
			if (!cxsd_ok && read_qcom_stat("/sys/kernel/debug/qcom_stats/cxsd", qc)) {
				cxsd_ok = 1; cxsd_c = qc["cnt"]; cxsd_m = qc["ms"]; cxsd_src = "qcom_stats"
			}

			printf "%d %d %d %d %d %d %d %s %d %s %d %s %s %s %d %s %s %s\n", \
				reg_ok, reg_un, reg_miss, bus_ok, bus_un, bus_miss, \
				so_ok, so, sf_ok, sf, \
				aosd_ok, aosd_c, aosd_m, aosd_src, \
				cxsd_ok, cxsd_c, cxsd_m, cxsd_src
			exit
		}
	' 2>/dev/null)" || out=""

	if [ -n "$out" ]; then
		read -r DS_REG_OK DS_REG_UNSYNCED DS_REG_MISSING DS_BUS_OK DS_BUS_UNSYNCED DS_BUS_MISSING \
			DS_SUSP_OK_AVAIL DS_SUSP_OK DS_SUSP_FAIL_AVAIL DS_SUSP_FAIL \
			DS_AOSD_AVAIL DS_AOSD_CNT DS_AOSD_MS DS_AOSD_SRC \
			DS_CXSD_AVAIL DS_CXSD_CNT DS_CXSD_MS DS_CXSD_SRC <<EOF
$out
EOF
	fi

	is_uint "$DS_REG_OK" || DS_REG_OK=0
	is_uint "$DS_REG_UNSYNCED" || DS_REG_UNSYNCED=0
	is_uint "$DS_REG_MISSING" || DS_REG_MISSING=7
	is_uint "$DS_BUS_OK" || DS_BUS_OK=0
	is_uint "$DS_BUS_UNSYNCED" || DS_BUS_UNSYNCED=0
	is_uint "$DS_BUS_MISSING" || DS_BUS_MISSING=6
	DS_SYNC_OK=$((DS_REG_OK + DS_BUS_OK))
	DS_SYNC_UNSYNCED=$((DS_REG_UNSYNCED + DS_BUS_UNSYNCED))
	DS_SYNC_MISSING=$((DS_REG_MISSING + DS_BUS_MISSING))

	[ "$DS_SUSP_OK" = "N" ] && DS_SUSP_OK=""
	[ "$DS_SUSP_FAIL" = "N" ] && DS_SUSP_FAIL=""
	[ "$DS_AOSD_CNT" = "N" ] && DS_AOSD_CNT=""
	[ "$DS_AOSD_MS" = "N" ] && DS_AOSD_MS=""
	[ "$DS_CXSD_CNT" = "N" ] && DS_CXSD_CNT=""
	[ "$DS_CXSD_MS" = "N" ] && DS_CXSD_MS=""

	if [ "$DS_SUSP_FAIL_AVAIL" = "1" ] && is_uint "$DS_SUSP_FAIL" && [ "$DS_SUSP_FAIL" != "0" ]; then
		DS_LAST_FAIL_DEV="$(rd /sys/power/suspend_stats/last_failed_dev)"
		local _fe
		_fe="$(rd /sys/power/suspend_stats/last_failed_errno)"
		is_signed_int "$_fe" && DS_LAST_FAIL_ERRNO="$_fe"
		DS_LAST_FAIL_STEP="$(rd /sys/power/suspend_stats/last_failed_step)"
	fi

	if [ "$DS_SYNC_OK" -eq "$DS_SYNC_TOTAL" ]; then
		DS_SYNC_STATE="synced"
	elif [ "$DS_SYNC_MISSING" -eq "$DS_SYNC_TOTAL" ]; then
		DS_SYNC_STATE="unavailable"
	elif [ "$DS_SYNC_OK" -gt 0 ]; then
		DS_SYNC_STATE="partial"
	else
		DS_SYNC_STATE="unsynced"
	fi

	# Hardware deep sleep status is strictly based on valid AOSD records (never s2idle suspend_stats).
	if [ "$DS_AOSD_AVAIL" != "1" ] || ! is_uint "$DS_AOSD_CNT"; then
		DS_ACTUAL_STATE="unavailable"
	elif [ "$DS_AOSD_CNT" != "0" ]; then
		DS_ACTUAL_STATE="aosd_recorded"
	else
		DS_ACTUAL_STATE="no_aosd_yet"
	fi
}

deep_sleep_status_json() {
	deep_sleep_collect_status
	local susp_avail=0 rpmh_avail=0
	{ [ "$DS_SUSP_OK_AVAIL" = "1" ] || [ "$DS_SUSP_FAIL_AVAIL" = "1" ]; } && susp_avail=1
	{ [ "$DS_AOSD_AVAIL" = "1" ] || [ "$DS_CXSD_AVAIL" = "1" ]; } && rpmh_avail=1
	printf '{"sync_enabled":%d,"sync_state":"%s","sync_ok":%d,"sync_unsynced":%d,"sync_missing":%d,"sync_total":%d,"reg_ok":%d,"reg_unsynced":%d,"reg_missing":%d,"reg_total":%d,"bus_ok":%d,"bus_unsynced":%d,"bus_missing":%d,"bus_total":%d,"uart_present":%d,"uart_bound":%d,"actual_state":"%s","suspend_avail":%d,"suspend_ok_avail":%d,"suspend_fail_avail":%d,"suspend_success":%s,"suspend_fail":%s,"last_failed_dev":"%s","last_failed_errno":%s,"last_failed_step":"%s","rpmh_avail":%d,"aosd_avail":%d,"aosd_src":"%s","aosd_count":%s,"aosd_ms":%s,"cxsd_avail":%d,"cxsd_src":"%s","cxsd_count":%s,"cxsd_ms":%s}' \
		"$DS_SYNC_ENABLED" "$(json_esc "$DS_SYNC_STATE")" \
		"$DS_SYNC_OK" "$DS_SYNC_UNSYNCED" "$DS_SYNC_MISSING" "$DS_SYNC_TOTAL" \
		"$DS_REG_OK" "$DS_REG_UNSYNCED" "$DS_REG_MISSING" "$DS_REG_TOTAL" \
		"$DS_BUS_OK" "$DS_BUS_UNSYNCED" "$DS_BUS_MISSING" "$DS_BUS_TOTAL" \
		"$DS_UART_PRESENT" "$DS_UART_BOUND" \
		"$(json_esc "$DS_ACTUAL_STATE")" \
		"$susp_avail" "${DS_SUSP_OK_AVAIL:-0}" "${DS_SUSP_FAIL_AVAIL:-0}" \
		"$(json_uint_or_null "$DS_SUSP_OK")" "$(json_uint_or_null "$DS_SUSP_FAIL")" \
		"$(json_esc "$DS_LAST_FAIL_DEV")" "$(json_int_or_null "$DS_LAST_FAIL_ERRNO")" "$(json_esc "$DS_LAST_FAIL_STEP")" \
		"$rpmh_avail" "${DS_AOSD_AVAIL:-0}" "$(json_esc "$DS_AOSD_SRC")" \
		"$(json_uint_or_null "$DS_AOSD_CNT")" "$(json_uint_or_null "$DS_AOSD_MS")" \
		"${DS_CXSD_AVAIL:-0}" "$(json_esc "$DS_CXSD_SRC")" \
		"$(json_uint_or_null "$DS_CXSD_CNT")" "$(json_uint_or_null "$DS_CXSD_MS")"
}

cmd_sleep_get() {
	local sjson ts
	sjson="$(deep_sleep_status_json)"
	ts="$(date +%s 2>/dev/null || echo 0)"
	is_uint "$ts" || ts=0
	printf '{"ok":true,"sample_ts":%s,"deep_sleep":%s}\n' "$ts" "$sjson"
}

API_WARNING=""
warn() {
	if [ -n "$API_WARNING" ]; then
		API_WARNING="$API_WARNING，$1"
	else
		API_WARNING="$1"
	fi
}

warning_json() {
	[ -z "$API_WARNING" ] || printf ',"warning":"%s"' "$(json_esc "$API_WARNING")"
}

# Separate locks share WALT's flock / PID-start-time fallback implementation.
control_lock() (
	local domain="$1"
	shift
	WALT_LOCK_DIR="$DATA_DIR/.${domain}_lock"
	WALT_LOCK_FILE="$DATA_DIR/.$domain.lock"
	walt_lock || fail "$domain 操作繁忙，请稍后重试"
	trap 'walt_unlock' EXIT
	"$@"
)

write_exact() {
	wr "$1" "$2" && [ "$(rd "$1")" = "$2" ]
}

save_marker() {
	local tmp="$1.tmp.$$"
	printf '%s\n' "$2" > "$tmp" && mv -f "$tmp" "$1" || { rm -f "$tmp"; return 1; }
}

# ---- Tuning (RAM-adaptive memcomp + VM) ----
detect_memcomp_tier() {
	local mem_kb mem_mb
	mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	case "$mem_kb" in ''|*[!0-9]*) mem_kb=0 ;; esac
	mem_mb=$((mem_kb / 1024))
	if [ "$mem_mb" -le 13312 ]; then
		MC_RAM_GB=12
		MC_REC_KS=140
		MC_REC_DS=50
		MC_REC_MP=85
	elif [ "$mem_mb" -le 19456 ]; then
		MC_RAM_GB=16
		MC_REC_KS=120
		MC_REC_DS=45
		MC_REC_MP=75
	else
		MC_RAM_GB=24
		MC_REC_KS=90
		MC_REC_DS=35
		MC_REC_MP=60
	fi
}

load_tuning_defaults() {
	detect_memcomp_tier
	KSWAPD_SWAPPINESS="$MC_REC_KS"
	DIRECT_SWAPPINESS="$MC_REC_DS"
	MAX_COMP_PCT="$MC_REC_MP"
	RECOMP=0
	DEDUP=0
	WATERMARK_SCALE_FACTOR=50
	VFS_CACHE_PRESSURE=60
	DIRTY_RATIO=20
	DIRTY_BACKGROUND_RATIO=5
	COMPACTION_PROACTIVENESS=0
	WALT_MODE="balanced"
	WALT_OPT=1
	UFS_MODE="default"
	DEEP_SLEEP_SYNC=1
	ART_ISA_OPT=1
	PTSHARE_AUTO=1
}

read_walt_mode_from_file() {
	local file="$1" key value found=""
	[ -r "$file" ] || return 1
	while IFS='=' read -r key value; do
		value="$(printf '%s' "$value" | tr -d '\r')"
		[ "$key" = "WALT_MODE" ] || continue
		case "$value" in
			system|powersave|balanced|efficiency|performance) found="$value" ;;
		esac
	done < "$file"
	[ -n "$found" ] || return 1
	printf '%s' "$found"
	return 0
}

read_ufs_mode_from_file() {
	local file="$1" key value found=""
	[ -r "$file" ] || return 1
	while IFS='=' read -r key value; do
		value="$(printf '%s' "$value" | tr -d '\r')"
		[ "$key" = "UFS_MODE" ] || continue
		case "$value" in
			system|readahead|default|powersave) found="$value" ;;
		esac
	done < "$file"
	[ -n "$found" ] || return 1
	printf '%s' "$found"
	return 0
}

load_ufs_conf() {
	local saved_mode=""
	UFS_MODE="default"
	if saved_mode="$(read_ufs_mode_from_file "$TUNING_CONF")"; then
		UFS_MODE="$saved_mode"
	fi
}

load_walt_conf() {
	local saved_mode=""
	WALT_OPT=1
	WALT_MODE="balanced"
	read_settings "$TUNING_CONF" WALT_OPT
	if saved_mode="$(read_walt_mode_from_file "$TUNING_CONF")"; then
		WALT_MODE="$saved_mode"
		if [ "$WALT_MODE" = "system" ]; then
			WALT_OPT=0
		else
			WALT_OPT=1
		fi
	else
		# Legacy migration: WALT_OPT=0 stops all intervention; WALT_OPT=1 migrates to daily balanced.
		if [ "${WALT_OPT:-1}" -eq 0 ]; then
			WALT_MODE="system"
			WALT_OPT=0
		else
			WALT_MODE="balanced"
			WALT_OPT=1
		fi
	fi
}

load_tuning_conf() {
	load_tuning_defaults
	read_settings "$TUNING_CONF" KSWAPD_SWAPPINESS DIRECT_SWAPPINESS MAX_COMP_PCT RECOMP DEDUP WATERMARK_SCALE_FACTOR VFS_CACHE_PRESSURE DIRTY_RATIO DIRTY_BACKGROUND_RATIO COMPACTION_PROACTIVENESS WALT_OPT DEEP_SLEEP_SYNC ART_ISA_OPT PTSHARE_AUTO
	load_walt_conf
	load_ufs_conf
}

save_tuning_conf() {
	if [ "$WALT_MODE" = "system" ]; then
		WALT_OPT=0
	else
		WALT_OPT=1
	fi
	local tmp="$TUNING_CONF.tmp.$$"
	if ! cat > "$tmp" <<EOF
KSWAPD_SWAPPINESS=$KSWAPD_SWAPPINESS
DIRECT_SWAPPINESS=$DIRECT_SWAPPINESS
MAX_COMP_PCT=$MAX_COMP_PCT
RECOMP=$RECOMP
DEDUP=$DEDUP
WATERMARK_SCALE_FACTOR=$WATERMARK_SCALE_FACTOR
VFS_CACHE_PRESSURE=$VFS_CACHE_PRESSURE
DIRTY_RATIO=$DIRTY_RATIO
DIRTY_BACKGROUND_RATIO=$DIRTY_BACKGROUND_RATIO
COMPACTION_PROACTIVENESS=$COMPACTION_PROACTIVENESS
WALT_MODE=$WALT_MODE
WALT_OPT=$WALT_OPT
UFS_MODE=$UFS_MODE
DEEP_SLEEP_SYNC=$DEEP_SLEEP_SYNC
ART_ISA_OPT=$ART_ISA_OPT
PTSHARE_AUTO=$PTSHARE_AUTO
EOF
	then
		rm -f "$tmp" 2>/dev/null
		return 1
	fi
	if ! mv -f "$tmp" "$TUNING_CONF" 2>/dev/null; then
		rm -f "$tmp" 2>/dev/null
		return 1
	fi
	return 0
}

# ---- memcomp Boot Compressor Config (matches post-fs-data.sh select_memcomp; never sourced) ----
read_memcomp_conf() {
	MEMCOMP_COMPRESSOR="lz4"
	if [ -f "$MEMCOMP_CONF" ] && [ ! -L "$MEMCOMP_CONF" ] && [ -r "$MEMCOMP_CONF" ] && {
		printf 'COMPRESSOR=zstd\n' | cmp -s - "$MEMCOMP_CONF" ||
		printf 'COMPRESSOR=zstd' | cmp -s - "$MEMCOMP_CONF"
	}; then
		MEMCOMP_COMPRESSOR="zstd"
	fi
}

save_memcomp_conf() {
	case "$MEMCOMP_COMPRESSOR" in
		lz4|zstd) ;;
		*) return 1 ;;
	esac
	local tmp="$MEMCOMP_CONF.tmp.$$"
	rm -f "$tmp" 2>/dev/null
	printf 'COMPRESSOR=%s\n' "$MEMCOMP_COMPRESSOR" > "$tmp" 2>/dev/null || {
		rm -f "$tmp" 2>/dev/null
		return 1
	}
	if ! mv -f "$tmp" "$MEMCOMP_CONF" 2>/dev/null; then
		rm -f "$tmp" 2>/dev/null
		return 1
	fi
	chmod 0644 "$MEMCOMP_CONF" 2>/dev/null || true
	return 0
}

memcomp_actual_algo() {
	local a=""
	if [ -r /sys/kernel/mm/memcomp/compressor ]; then
		a="$(rd /sys/kernel/mm/memcomp/compressor)"
	fi
	if [ -z "$a" ] && [ -r /sys/kernel/mm/memcomp/algorithm ]; then
		a="$(rd /sys/kernel/mm/memcomp/algorithm)"
	fi
	printf '%s' "$a"
}

memcomp_collect_status() {
	read_memcomp_conf
	MC_OK=0
	MC_ALGO="none"
	MC_BOOT_SUPPORTED=0
	MC_BOOT_COMP=""
	MC_BOOT_STATE="unsupported"
	MC_NEXT_COMP="$MEMCOMP_COMPRESSOR"
	MC_REBOOT_PENDING=0

	if [ -d /sys/kernel/mm/memcomp ]; then
		MC_OK=1
		MC_ALGO="$(memcomp_actual_algo)"
		[ -z "$MC_ALGO" ] && MC_ALGO="unknown"
	fi
	if [ -e /sys/kernel/mm/memcomp/boot_compressor ]; then
		if [ ! -r /sys/kernel/mm/memcomp/boot_compressor ]; then
			MC_BOOT_SUPPORTED=0
			MC_BOOT_COMP=""
			MC_BOOT_STATE="unreadable"
		else
			MC_BOOT_SUPPORTED=1
			MC_BOOT_COMP="$(rd /sys/kernel/mm/memcomp/boot_compressor)"
			case "$MC_BOOT_COMP" in
				lz4|zstd)
					{ [ "$MC_ALGO" = "none" ] || [ "$MC_ALGO" = "unknown" ]; } && MC_ALGO="$MC_BOOT_COMP"
					if [ "$MC_BOOT_COMP" = "$MC_NEXT_COMP" ]; then
						MC_BOOT_STATE="matched"
						MC_REBOOT_PENDING=0
					else
						MC_BOOT_STATE="mismatch"
						MC_REBOOT_PENDING=1
					fi
					;;
				pending)
					MC_BOOT_STATE="pending"
					MC_REBOOT_PENDING=0
					;;
				disabled)
					MC_BOOT_STATE="disabled"
					MC_REBOOT_PENDING=0
					;;
				*)
					MC_BOOT_STATE="unreadable"
					MC_REBOOT_PENDING=0
					;;
			esac
		fi
	fi
}

cmd_memcomp_get() {
	memcomp_collect_status
	printf '{"ok":true,"has_memcomp":%d,"algo":"%s","boot_compressor":"%s","boot_compressor_supported":%d,"boot_state":"%s","next_compressor":"%s","reboot_pending":%d%s}\n' \
		"$MC_OK" "$(json_esc "$MC_ALGO")" "$(json_esc "$MC_BOOT_COMP")" "$MC_BOOT_SUPPORTED" "$(json_esc "$MC_BOOT_STATE")" "$(json_esc "$MC_NEXT_COMP")" "$MC_REBOOT_PENDING" "$(warning_json)"
}

cmd_memcomp_set() {
	local req="$1"
	case "$req" in
		compressor=*) req="${req#*=}" ;;
	esac
	case "$req" in
		lz4|zstd) ;;
		*) fail "仅支持 lz4 或 zstd" ;;
	esac
	[ -e /sys/kernel/mm/memcomp/boot_compressor ] || fail "当前内核不支持启动切换 memcomp 算法"
	[ -r /sys/kernel/mm/memcomp/boot_compressor ] || fail "memcomp 启动状态节点不可读"
	MEMCOMP_COMPRESSOR="$req"
	save_memcomp_conf || fail "写入 memcomp 配置失败"
	read_memcomp_conf
	[ "$MEMCOMP_COMPRESSOR" = "$req" ] || fail "memcomp 配置读回不符"
	warn "启动压缩算法需在重启后验证"
	klog "memcomp next-boot compressor saved: $MEMCOMP_COMPRESSOR"
	cmd_memcomp_get
}

vm_set() {
	local path="$1" want="$2" have
	if [ "$3" = optional ] && [ ! -e "$path" ]; then
		warn "缺少可选节点 ${path##*/}"
		return 0
	fi
	if [ "$path" = /proc/sys/kernel/printk_devkmsg ]; then
		[ "$(rd "$path")" = "$want" ] && return 0
		if grep -Eq '(^|[[:space:]])printk\.devkmsg=(on|off|ratelimit)([[:space:]]|$)' /proc/cmdline 2>/dev/null; then
			warn "printk.devkmsg 由启动参数锁定，保留当前值"
			return 0
		fi
	fi
	if wr "$path" "$want"; then
		have="$(rd "$path")"
		case "$path" in
			*/printk) have="$(printf '%s\n' "$have" | awk '{$1=$1; print}')" ;;
			*/lru_gen/enabled|*/rps_cpus) have="$(printf '%s' "$have" | tr A-F a-f | sed 's/^0x//; s/^0*//')" ;;
			*) case "$have" in Y|y|true) have=1 ;; N|n|false) have=0 ;; esac ;;
		esac
		[ "$have" = "$want" ] && return 0
	fi
	vm_failed="$vm_failed ${path##*/}"
	return 1
}

vm_memcomp_flag() {
	local path="/sys/kernel/mm/memcomp/$1"
	if [ -e "${path}_enable" ]; then
		vm_set "${path}_enable" "$2"
	elif [ -e "$path" ]; then
		vm_set "$path" "$2"
	elif [ "$2" = 1 ]; then
		warn "缺少 $1 节点，未应用"
	fi
}

apply_vm_tuning() {
	local vm_failed="" _r actual_mc_algo boot_mc_state="" eff_recomp="$RECOMP" eff_dedup="$DEDUP"
	actual_mc_algo="$(memcomp_actual_algo)"
	if [ -e /sys/kernel/mm/memcomp/boot_compressor ]; then
		if [ -r /sys/kernel/mm/memcomp/boot_compressor ]; then
			boot_mc_state="$(rd /sys/kernel/mm/memcomp/boot_compressor)"
			[ "$boot_mc_state" = "lz4" ] || { eff_recomp=0; eff_dedup=0; }
		else
			eff_recomp=0
			eff_dedup=0
		fi
	elif [ "$actual_mc_algo" != "lz4" ]; then
		eff_recomp=0
		eff_dedup=0
	fi
	if [ "$eff_recomp:$eff_dedup" != "$RECOMP:$DEDUP" ]; then
		warn "当前压缩算法不支持重压缩或去重，相关请求未应用"
	fi
	if [ -e /sys/module/memcomp/parameters/kswapd_swappiness ]; then
		vm_set /sys/module/memcomp/parameters/kswapd_swappiness "$KSWAPD_SWAPPINESS"
		vm_set /sys/module/memcomp/parameters/direct_swappiness "$DIRECT_SWAPPINESS"
		vm_set /sys/module/memcomp/parameters/max_stored_pct "$MAX_COMP_PCT"
	elif [ -e /sys/kernel/mm/memcomp/kswapd_swappiness ]; then
		vm_set /sys/kernel/mm/memcomp/kswapd_swappiness "$KSWAPD_SWAPPINESS"
		vm_set /sys/kernel/mm/memcomp/direct_swappiness "$DIRECT_SWAPPINESS"
		vm_set /sys/kernel/mm/memcomp/max_comp_pct "$MAX_COMP_PCT"
	else
		vm_set /proc/sys/vm/swappiness "$KSWAPD_SWAPPINESS"
		vm_set /proc/sys/vm/page-cluster 0
		warn "仅应用通用交换参数，缺少 memcomp 专用节点"
	fi
	vm_memcomp_flag recomp "$eff_recomp"
	vm_memcomp_flag recomp_dict 0
	vm_memcomp_flag dedup "$eff_dedup"
	vm_set /proc/sys/vm/watermark_scale_factor "$WATERMARK_SCALE_FACTOR"
	vm_set /proc/sys/vm/vfs_cache_pressure "$VFS_CACHE_PRESSURE"
	vm_set /proc/sys/vm/dirty_ratio "$DIRTY_RATIO"
	vm_set /proc/sys/vm/dirty_background_ratio "$DIRTY_BACKGROUND_RATIO"
	vm_set /proc/sys/vm/compaction_proactiveness "$COMPACTION_PROACTIVENESS" optional
	vm_set /proc/sys/vm/ptshare_auto "$PTSHARE_AUTO" optional
	vm_set /sys/kernel/mm/lru_gen/enabled 3 optional
	vm_set /proc/sys/kernel/printk_devkmsg ratelimit optional
	vm_set /proc/sys/kernel/sched_schedstats 0 optional
	vm_set /proc/sys/kernel/printk "3 4 1 3" optional
	for _r in /sys/class/net/wlan0/queues/rx-*/rps_cpus; do
		[ -e "$_r" ] && vm_set "$_r" 3c optional
	done
	vm_set /sys/kernel/tracing/tracing_on 0 optional
	if [ -n "$vm_failed" ]; then
		VM_ERROR="写入或读回失败$vm_failed"
		klog "vm: $VM_ERROR"
		return 1
	fi
	return 0
}

apply_tuning() {
	local rc=0
	load_tuning_conf
	apply_vm_tuning || rc=1
	apply_walt || rc=1
	apply_ufs || rc=1
	walt_collect_status
	ufs_collect_status
	case "$WALT_EFF_STATE" in applied|system) ;; *) warn "WALT $WALT_EFF_STATE" ;; esac
	case "$UFS_EFF_STATE" in applied|system) ;; *) warn "UFS $UFS_EFF_STATE" ;; esac
	if [ -n "$API_WARNING" ]; then
		klog "tuning: $API_WARNING"
		[ "$rc" = 0 ] && rc=3
	fi
	return "$rc"
}

# ---- WALT Daily Scheduling (system / powersave / balanced / performance) ----
walt_boot_id() {
	local bid
	bid="$(rd /proc/sys/kernel/random/boot_id)"
	if [ -n "$bid" ]; then
		printf '%s' "$bid"
		return 0
	fi
	bid="$(awk '/^btime / {print $2; exit}' /proc/stat 2>/dev/null)"
	printf '%s' "${bid:-unknown}"
}

walt_flock_bin() {
	if [ -x /system/bin/flock ]; then
		printf '%s' /system/bin/flock
		return 0
	fi
	command -v flock 2>/dev/null || return 1
}

walt_pid_start() {
	local pid="$1" stat_line rest state st
	[ -r "/proc/$pid/stat" ] || return 1
	stat_line="$(cat "/proc/$pid/stat" 2>/dev/null)" || return 1
	case "$stat_line" in
		*') '*) rest="${stat_line##*) }" ;;
		*) return 1 ;;
	esac
	set -- $rest
	state="$1"
	st="${20}"
	[ -n "$state" ] && [ "$state" != "Z" ] && is_uint "$st" || return 1
	printf '%s' "$st"
}

walt_owner_is_stale() {
	local owner="$1" bid pid start cur_bid cur_start
	[ -n "$owner" ] || return 1
	IFS=':' read -r bid pid start <<EOF
$owner
EOF
	is_uint "$pid" && is_uint "$start" && [ -n "$bid" ] || return 0
	cur_bid="$(walt_boot_id)"
	[ "$bid" = "$cur_bid" ] || return 0
	[ -d "/proc/$pid" ] || return 0
	cur_start="$(walt_pid_start "$pid")" || return 0
	[ "$cur_start" = "$start" ] || return 0
	return 1
}

walt_lock() {
	mkdir -p "$DATA_DIR" 2>/dev/null || return 1
	WALT_LOCK_MODE=""
	WALT_LOCK_OWNER=""
	local flock_bin tries=0 owner="" cur_owner="" my_start="" my_owner="" tmp_owner=""
	local reclaim_dir="$WALT_LOCK_DIR.reclaim" stale_dir=""

	if flock_bin="$(walt_flock_bin)"; then
		( : >> "$WALT_LOCK_FILE" ) 2>/dev/null || return 1
		# mksh can set close-on-exec on persistent descriptors. Pass the lock
		# fd explicitly to each flock invocation, including the unlock path.
		exec 9>>"$WALT_LOCK_FILE" || return 1
		while ! "$flock_bin" -n 9 9>&9 2>/dev/null; do
			tries=$((tries + 1))
			if [ "$tries" -ge 30 ]; then
				exec 9>&-
				return 1
			fi
			if ! sleep 0.1 2>/dev/null; then
				sleep 1
				tries=$((tries + 4))
			fi
		done
		WALT_LOCK_MODE="flock"
		return 0
	fi

	my_start="$(walt_pid_start "$$")" || my_start="0"
	my_owner="$(walt_boot_id):$$:$my_start"
	while ! mkdir "$WALT_LOCK_DIR" 2>/dev/null; do
		tries=$((tries + 1))
		owner="$(rd "$WALT_LOCK_DIR/owner")"
		if { [ -n "$owner" ] && walt_owner_is_stale "$owner"; } ||
		   { [ -z "$owner" ] && [ "$tries" -ge 10 ]; }; then
			if mkdir "$reclaim_dir" 2>/dev/null; then
				cur_owner="$(rd "$WALT_LOCK_DIR/owner")"
				stale_dir=""
				if { [ -n "$owner" ] && [ "$cur_owner" = "$owner" ]; } ||
				   { [ -z "$owner" ] && [ -z "$cur_owner" ]; }; then
					stale_dir="$WALT_LOCK_DIR.stale.$$"
					if mv "$WALT_LOCK_DIR" "$stale_dir" 2>/dev/null; then
						rm -rf "$stale_dir" 2>/dev/null
					else
						stale_dir=""
					fi
				fi
				rmdir "$reclaim_dir" 2>/dev/null || true
				if [ -n "$stale_dir" ] && [ "$tries" -lt 30 ]; then
					continue
				fi
			fi
		fi
		[ "$tries" -ge 30 ] && return 1
		if ! sleep 0.1 2>/dev/null; then
			sleep 1
			tries=$((tries + 4))
		fi
	done
	tmp_owner="$WALT_LOCK_DIR/.owner.$$"
	if ! printf '%s\n' "$my_owner" > "$tmp_owner" 2>/dev/null ||
	   ! mv -f "$tmp_owner" "$WALT_LOCK_DIR/owner" 2>/dev/null; then
		rm -f "$tmp_owner" 2>/dev/null
		rmdir "$WALT_LOCK_DIR" 2>/dev/null || true
		return 1
	fi
	WALT_LOCK_MODE="mkdir"
	WALT_LOCK_OWNER="$my_owner"
	return 0
}

walt_unlock() {
	local flock_bin cur_owner
	if [ "$WALT_LOCK_MODE" = "flock" ]; then
		flock_bin="$(walt_flock_bin)" || flock_bin="flock"
		"$flock_bin" -u 9 9>&9 2>/dev/null || true
		exec 9>&-
	elif [ "$WALT_LOCK_MODE" = "mkdir" ] && [ -n "$WALT_LOCK_OWNER" ]; then
		cur_owner="$(rd "$WALT_LOCK_DIR/owner")"
		if [ "$cur_owner" = "$WALT_LOCK_OWNER" ]; then
			rm -f "$WALT_LOCK_DIR/owner" "$WALT_LOCK_DIR/.owner.$$" 2>/dev/null
			rmdir "$WALT_LOCK_DIR" 2>/dev/null || true
		fi
	fi
	WALT_LOCK_MODE=""
	WALT_LOCK_OWNER=""
}

walt_state_is_current_boot() {
	local bid sbid
	[ -r "$WALT_STATE" ] || return 1
	bid="$(walt_boot_id)"
	sbid="$(awk -F'\t' '$1=="BOOT_ID"{print $2; exit}' "$WALT_STATE" 2>/dev/null)"
	[ -n "$bid" ] && [ "$bid" = "$sbid" ]
}

walt_state_lookup() {
	local target_path="$1"
	[ -r "$WALT_STATE" ] || return 1
	awk -F'\t' -v p="$target_path" '$1=="NODE" && $2==p {print $3 "\t" $4; found=1; exit} END {exit !found}' "$WALT_STATE" 2>/dev/null
}

walt_norm_val() {
	local v="$1" t
	t="$(printf '\t')"
	case "$v" in
		*"$t"*|*'  '*|' '*|*' ')
			printf '%s' "$v" | tr '\t' ' ' | awk '{$1=$1; print}'
			;;
		*)
			printf '%s' "$v"
			;;
	esac
}

walt_val_matches() {
	local path="$1" cur target
	cur="$(walt_norm_val "$2")"
	target="$(walt_norm_val "$3")"
	[ "$cur" = "$target" ] && return 0
	case "$path" in
		*/cpu.uclamp.min|*/cpu.uclamp.max)
			[ "$cur" = "${target}.00" ] && return 0
			[ "$target" = "100" ] && [ "$cur" = "max" ] && return 0
			;;
	esac
	return 1
}

# Ignore Perf HAL entries left in tracking state by older profiles this boot.
walt_is_perf_hal_node() {
	case "$1" in
		/sys/devices/system/cpu/cpufreq/policy[06]/walt/pl|\
		/sys/devices/system/cpu/cpufreq/policy0/walt/hispeed_load|\
		/sys/devices/system/cpu/cpufreq/policy0/walt/up_rate_limit_us|\
		/dev/cpuctl/top-app/cpu.uclamp.min) return 0 ;;
		*) return 1 ;;
	esac
}

walt_profile_params() {
	# Leave both PL nodes, P0 hispeed_load and up_rate_limit_us, and top-app
	# uclamp.min to vendor.qti.hardware.perf2 for dynamic boosts.
	local mode="$1"
	WP_P0_HF=""; WP_P0_HCF=""; WP_UPMIG=""; WP_DNMIG=""; WP_IN_FREQ=""; WP_SLIDE=""
	case "$mode" in
		powersave)
			WP_P0_RTG=748800; WP_P0_DN=500
			WP_P6_HL=90; WP_P6_HF=1401600; WP_P6_RTG=1017600; WP_P6_UP=2000; WP_P6_DN=500
			WP_CONS_PL=0; WP_IN_MS=40; WP_UC_LS=1; WP_DISP_LS=0
			return 0
			;;
		balanced)
			# 120Hz daily smoothness: conservative PL + quick ramp + gentle hold, no freq cap or bg throttle.
			WP_P0_RTG=1152000; WP_P0_DN=2000
			WP_P6_HL=80; WP_P6_HF=1689600; WP_P6_RTG=1401600; WP_P6_UP=500;  WP_P6_DN=1000
			WP_CONS_PL=1; WP_IN_MS=60; WP_UC_LS=1; WP_DISP_LS=1
			return 0
			;;
		efficiency)
			# Multi-window 120Hz efficiency (reference a72860859): higher migration thresholds & 2-core Silver touch boost,
			# respecting Perf HAL-managed nodes and avoiding background uclamp throttling.
			WP_P0_HF=1363200; WP_P0_HCF=748800; WP_P0_RTG=1152000; WP_P0_DN=3000
			WP_P6_HL=90; WP_P6_HF=1958400; WP_P6_RTG=1209600; WP_P6_UP=500; WP_P6_DN=1500
			WP_CONS_PL=0; WP_UPMIG=95; WP_DNMIG=85
			WP_IN_MS=60; WP_IN_FREQ="1152000 1152000 0 0 0 0 0 0"; WP_SLIDE=1
			WP_UC_LS=1; WP_DISP_LS=1
			return 0
			;;
		performance)
			WP_P0_RTG=1401600; WP_P0_DN=3000
			WP_P6_HL=75; WP_P6_HF=2073600; WP_P6_RTG=1689600; WP_P6_UP=500;  WP_P6_DN=2000
			WP_CONS_PL=0; WP_IN_MS=80; WP_UC_LS=1; WP_DISP_LS=1
			return 0
			;;
		*) return 1 ;;
	esac
}

walt_emit_profile() {
	local mode="$1" p0_walt="$2" p6_walt="$3"
	walt_profile_params "$mode" || return 1
	if [ "$p0_walt" = "1" ]; then
		[ -n "$WP_P0_HF" ] && printf '%s\t%s\n' "/sys/devices/system/cpu/cpufreq/policy0/walt/hispeed_freq" "$WP_P0_HF"
		[ -n "$WP_P0_HCF" ] && printf '%s\t%s\n' "/sys/devices/system/cpu/cpufreq/policy0/walt/hispeed_cond_freq" "$WP_P0_HCF"
		printf '%s\t%s\n' \
			"/sys/devices/system/cpu/cpufreq/policy0/walt/rtg_boost_freq" "$WP_P0_RTG" \
			"/sys/devices/system/cpu/cpufreq/policy0/walt/down_rate_limit_us" "$WP_P0_DN"
	fi
	if [ "$p6_walt" = "1" ]; then
		printf '%s\t%s\n' \
			"/sys/devices/system/cpu/cpufreq/policy6/walt/hispeed_load" "$WP_P6_HL" \
			"/sys/devices/system/cpu/cpufreq/policy6/walt/hispeed_freq" "$WP_P6_HF" \
			"/sys/devices/system/cpu/cpufreq/policy6/walt/rtg_boost_freq" "$WP_P6_RTG" \
			"/sys/devices/system/cpu/cpufreq/policy6/walt/up_rate_limit_us" "$WP_P6_UP" \
			"/sys/devices/system/cpu/cpufreq/policy6/walt/down_rate_limit_us" "$WP_P6_DN"
	fi
	if [ "$p0_walt" = "1" ] || [ "$p6_walt" = "1" ]; then
		printf '%s\t%s\n' "/proc/sys/walt/sched_conservative_pl" "$WP_CONS_PL"
		[ -n "$WP_UPMIG" ] && printf '%s\t%s\n' "/proc/sys/walt/sched_upmigrate" "$WP_UPMIG"
		[ -n "$WP_DNMIG" ] && printf '%s\t%s\n' "/proc/sys/walt/sched_downmigrate" "$WP_DNMIG"
		printf '%s\t%s\n' "/proc/sys/walt/input_boost/input_boost_ms" "$WP_IN_MS"
		[ -n "$WP_IN_FREQ" ] && printf '%s\t%s\n' "/proc/sys/walt/input_boost/input_boost_freq" "$WP_IN_FREQ"
		[ -n "$WP_SLIDE" ] && printf '%s\t%s\n' "/proc/sys/fbg/slide_boost_enabled" "$WP_SLIDE"
		printf '%s\t%s\n' \
			"/dev/cpuctl/top-app/cpu.uclamp.latency_sensitive" "$WP_UC_LS" \
			"/dev/cpuctl/display/cpu.uclamp.latency_sensitive" "$WP_DISP_LS"
	fi
}

apply_walt_locked() {
	# Caller holds walt_lock. Re-read config under lock to avoid stale concurrent writes.
	load_walt_conf
	local bid tab
	bid="$(walt_boot_id)"
	tab="$(printf '\t')"

	# Discard tracking state from any previous boot.
	if [ -e "$WALT_STATE" ] && ! walt_state_is_current_boot; then
		rm -f "$WALT_STATE" "$WALT_RESTORE_INFO" 2>/dev/null
	fi

	if [ "$WALT_MODE" = "system" ]; then
		if walt_state_is_current_boot; then
			local tag path orig last cur restored=0 skipped=0 failed=0 keep_err=0
			local keep_tmp="$WALT_STATE.keep.$$"
			local mig_tmp="$WALT_STATE.rmig.$$"
			if ! : > "$keep_tmp" 2>/dev/null; then
				keep_tmp=""
				keep_err=1
			fi
			: > "$mig_tmp" 2>/dev/null || mig_tmp=""
			while IFS="$tab" read -r tag path orig last; do
				[ "$tag" = "NODE" ] || continue
				[ -n "$path" ] || continue
				walt_is_perf_hal_node "$path" && continue
				if [ ! -r "$path" ] || [ ! -w "$path" ]; then
					failed=$((failed + 1))
					if [ -n "$keep_tmp" ]; then
						printf 'NODE\t%s\t%s\t%s\n' "$path" "$orig" "$last" >> "$keep_tmp" 2>/dev/null || keep_err=1
					else
						keep_err=1
					fi
					continue
				fi
				cur="$(walt_norm_val "$(rd "$path")")"
				if [ -z "$cur" ]; then
					failed=$((failed + 1))
					if [ -n "$keep_tmp" ]; then
						printf 'NODE\t%s\t%s\t%s\n' "$path" "$orig" "$last" >> "$keep_tmp" 2>/dev/null || keep_err=1
					else
						keep_err=1
					fi
					continue
				fi
				if [ "$cur" = "$last" ]; then
					if [ "$cur" = "$orig" ] || wr "$path" "$orig"; then
						restored=$((restored + 1))
					elif [ -n "$mig_tmp" ] && { [ "$path" = "/proc/sys/walt/sched_upmigrate" ] || [ "$path" = "/proc/sys/walt/sched_downmigrate" ]; }; then
						printf 'NODE\t%s\t%s\t%s\n' "$path" "$orig" "$last" >> "$mig_tmp" 2>/dev/null || keep_err=1
					else
						failed=$((failed + 1))
						if [ -n "$keep_tmp" ]; then
							printf 'NODE\t%s\t%s\t%s\n' "$path" "$orig" "$last" >> "$keep_tmp" 2>/dev/null || keep_err=1
						else
							keep_err=1
						fi
					fi
				else
					skipped=$((skipped + 1))
				fi
			done < "$WALT_STATE"
			# Second pass for coupled sched_upmigrate / sched_downmigrate ordering constraints.
			if [ -n "$mig_tmp" ] && [ -s "$mig_tmp" ]; then
				while IFS="$tab" read -r tag path orig last; do
					[ "$tag" = "NODE" ] || continue
					cur="$(walt_norm_val "$(rd "$path")")"
					if [ -n "$cur" ] && [ "$cur" = "$last" ] && { [ "$cur" = "$orig" ] || wr "$path" "$orig"; }; then
						restored=$((restored + 1))
					elif [ -n "$cur" ] && [ "$cur" != "$last" ]; then
						skipped=$((skipped + 1))
					else
						failed=$((failed + 1))
						if [ -n "$keep_tmp" ]; then
							printf 'NODE\t%s\t%s\t%s\n' "$path" "$orig" "$last" >> "$keep_tmp" 2>/dev/null || keep_err=1
						else
							keep_err=1
						fi
					fi
				done < "$mig_tmp"
			fi
			[ -n "$mig_tmp" ] && rm -f "$mig_tmp" 2>/dev/null
			if [ "$failed" -gt 0 ] || [ "$keep_err" -ne 0 ]; then
				if [ "$keep_err" -eq 0 ] && [ -n "$keep_tmp" ] && [ -s "$keep_tmp" ]; then
					local rem_tmp="$WALT_STATE.tmp.$$"
					if { printf 'BOOT_ID\t%s\nPROFILE\t%s\nAPPLIED_AT\t%s\n' "$bid" "system" "$(date +%s 2>/dev/null || echo 0)" && cat "$keep_tmp"; } > "$rem_tmp" 2>/dev/null; then
						mv -f "$rem_tmp" "$WALT_STATE" 2>/dev/null || rm -f "$rem_tmp" 2>/dev/null
					else
						rm -f "$rem_tmp" 2>/dev/null
					fi
				fi
				[ -n "$keep_tmp" ] && rm -f "$keep_tmp" 2>/dev/null
				klog "walt -> system partial failure: restored=$restored skipped=$skipped failed=$failed keep_err=$keep_err"
				return 1
			fi
			[ -n "$keep_tmp" ] && rm -f "$keep_tmp" 2>/dev/null
			rm -f "$WALT_STATE" 2>/dev/null
			local rtmp="$WALT_RESTORE_INFO.tmp.$$"
			printf 'BOOT_ID\t%s\nRESTORED\t%d\nSKIPPED\t%d\n' "$bid" "$restored" "$skipped" > "$rtmp" 2>/dev/null &&
				mv -f "$rtmp" "$WALT_RESTORE_INFO" 2>/dev/null || rm -f "$rtmp" 2>/dev/null
			klog "walt -> system: restored=$restored skipped_overwritten=$skipped"
		fi
		return 0
	fi

	local gov0 gov6 p0_walt=0 p6_walt=0
	gov0="$(rd /sys/devices/system/cpu/cpufreq/policy0/scaling_governor)"
	gov6="$(rd /sys/devices/system/cpu/cpufreq/policy6/scaling_governor)"
	[ "$gov0" = "walt" ] && p0_walt=1
	[ "$gov6" = "walt" ] && p6_walt=1
	if [ "$p0_walt" -eq 0 ] && [ "$p6_walt" -eq 0 ]; then
		klog "walt: skipped apply ($WALT_MODE), governor is not walt (p0=${gov0:-none} p6=${gov6:-none})"
		return 0
	fi

	mkdir -p "$DATA_DIR" 2>/dev/null || return 1
	local tmp_state="$WALT_STATE.tmp.$$"
	local prof_file="$DATA_DIR/.walt_prof.$$"
	if ! walt_emit_profile "$WALT_MODE" "$p0_walt" "$p6_walt" > "$prof_file" 2>/dev/null; then
		rm -f "$prof_file" 2>/dev/null
		return 1
	fi

	if ! printf 'BOOT_ID\t%s\nPROFILE\t%s\nAPPLIED_AT\t%s\n' "$bid" "$WALT_MODE" "$(date +%s 2>/dev/null || echo 0)" > "$tmp_state" 2>/dev/null; then
		rm -f "$prof_file" "$tmp_state" 2>/dev/null
		return 1
	fi
	local has_prev=0 write_err=0 state_err=0 applied_cnt=0
	local defer_up_target="" defer_up_orig="" defer_up_old_orig="" defer_up_old_last=""
	walt_state_is_current_boot && has_prev=1

	local path target cur after prev old_orig old_last eff_orig
	while IFS="$tab" read -r path target; do
		[ -n "$path" ] || continue
		old_orig=""; old_last=""
		if [ "$has_prev" -eq 1 ]; then
			prev="$(walt_state_lookup "$path" 2>/dev/null)" || prev=""
			if [ -n "$prev" ]; then
				IFS="$tab" read -r old_orig old_last <<EOF
$prev
EOF
			fi
		fi
		if [ ! -r "$path" ] || [ ! -w "$path" ]; then
			if [ -n "$old_last" ] && [ "$old_last" != "$old_orig" ]; then
				write_err=$((write_err + 1))
				printf 'NODE\t%s\t%s\t%s\n' "$path" "$old_orig" "$old_last" >> "$tmp_state" 2>/dev/null || state_err=1
			fi
			continue
		fi
		cur="$(walt_norm_val "$(rd "$path")")"
		if [ -z "$cur" ]; then
			if [ -n "$old_last" ] && [ "$old_last" != "$old_orig" ]; then
				write_err=$((write_err + 1))
				printf 'NODE\t%s\t%s\t%s\n' "$path" "$old_orig" "$old_last" >> "$tmp_state" 2>/dev/null || state_err=1
			fi
			continue
		fi
		case "$path" in
			/proc/sys/walt/sched_upmigrate|/proc/sys/walt/sched_downmigrate)
				if ! is_uint "$cur"; then
					if [ -n "$old_last" ] && [ "$old_last" != "$old_orig" ]; then
						write_err=$((write_err + 1))
						printf 'NODE\t%s\t%s\t%s\n' "$path" "$old_orig" "$old_last" >> "$tmp_state" 2>/dev/null || state_err=1
					fi
					continue
				fi
				;;
		esac
		if [ -n "$old_last" ] && [ "$cur" = "$old_last" ]; then
			eff_orig="$old_orig"
		else
			eff_orig="$cur"
		fi
		if walt_val_matches "$path" "$cur" "$target"; then
			after="$cur"
		else
			if ! wr "$path" "$target"; then
				if [ "$path" = "/proc/sys/walt/sched_upmigrate" ] && [ -z "$defer_up_target" ]; then
					defer_up_target="$target"
					defer_up_orig="$eff_orig"
					defer_up_old_orig="$old_orig"
					defer_up_old_last="$old_last"
					continue
				fi
				write_err=$((write_err + 1))
				if [ -n "$old_last" ] && [ "$cur" = "$old_last" ] && [ "$cur" != "$old_orig" ]; then
					printf 'NODE\t%s\t%s\t%s\n' "$path" "$old_orig" "$old_last" >> "$tmp_state" 2>/dev/null || state_err=1
				fi
				continue
			fi
			after="$(walt_norm_val "$(rd "$path")")"
			if [ -z "$after" ]; then
				write_err=$((write_err + 1))
				if [ -n "$old_last" ] && [ "$cur" = "$old_last" ] && [ "$cur" != "$old_orig" ]; then
					printf 'NODE\t%s\t%s\t%s\n' "$path" "$old_orig" "$old_last" >> "$tmp_state" 2>/dev/null || state_err=1
				fi
				continue
			fi
		fi
		if walt_val_matches "$path" "$after" "$target"; then
			applied_cnt=$((applied_cnt + 1))
		fi
		if [ "$after" != "$eff_orig" ]; then
			printf 'NODE\t%s\t%s\t%s\n' "$path" "$eff_orig" "$after" >> "$tmp_state" 2>/dev/null || state_err=1
		fi
	done < "$prof_file"

	# Retry sched_upmigrate once after sched_downmigrate in case previous downmigrate > new upmigrate.
	if [ -n "$defer_up_target" ]; then
		path="/proc/sys/walt/sched_upmigrate"
		cur="$(walt_norm_val "$(rd "$path")")"
		if wr "$path" "$defer_up_target"; then
			after="$(walt_norm_val "$(rd "$path")")"
			if [ -n "$after" ]; then
				walt_val_matches "$path" "$after" "$defer_up_target" && applied_cnt=$((applied_cnt + 1))
				if [ "$after" != "$defer_up_orig" ]; then
					printf 'NODE\t%s\t%s\t%s\n' "$path" "$defer_up_orig" "$after" >> "$tmp_state" 2>/dev/null || state_err=1
				fi
			else
				write_err=$((write_err + 1))
			fi
		else
			write_err=$((write_err + 1))
			if [ -n "$defer_up_old_last" ] && [ "$cur" = "$defer_up_old_last" ] && [ "$cur" != "$defer_up_old_orig" ]; then
				printf 'NODE\t%s\t%s\t%s\n' "$path" "$defer_up_old_orig" "$defer_up_old_last" >> "$tmp_state" 2>/dev/null || state_err=1
			fi
		fi
	fi

	# Selectively restore any node modified earlier this boot that is no longer part of the active profile.
	if [ "$has_prev" -eq 1 ]; then
		local tag p_path p_orig p_last orph_mig="$WALT_STATE.omig.$$"
		: > "$orph_mig" 2>/dev/null || orph_mig=""
		while IFS="$tab" read -r tag p_path p_orig p_last; do
			[ "$tag" = "NODE" ] || continue
			walt_is_perf_hal_node "$p_path" && continue
			awk -F'\t' -v p="$p_path" '$1==p{found=1;exit} END{exit !found}' "$prof_file" 2>/dev/null && continue
			if [ ! -r "$p_path" ] || [ ! -w "$p_path" ]; then
				write_err=$((write_err + 1))
				printf 'NODE\t%s\t%s\t%s\n' "$p_path" "$p_orig" "$p_last" >> "$tmp_state" 2>/dev/null || state_err=1
				continue
			fi
			cur="$(walt_norm_val "$(rd "$p_path")")"
			if [ -z "$cur" ]; then
				write_err=$((write_err + 1))
				printf 'NODE\t%s\t%s\t%s\n' "$p_path" "$p_orig" "$p_last" >> "$tmp_state" 2>/dev/null || state_err=1
				continue
			fi
			if [ "$cur" = "$p_last" ] && [ "$cur" != "$p_orig" ]; then
				if ! wr "$p_path" "$p_orig"; then
					if [ -n "$orph_mig" ] && { [ "$p_path" = "/proc/sys/walt/sched_upmigrate" ] || [ "$p_path" = "/proc/sys/walt/sched_downmigrate" ]; }; then
						printf 'NODE\t%s\t%s\t%s\n' "$p_path" "$p_orig" "$p_last" >> "$orph_mig" 2>/dev/null || state_err=1
					else
						write_err=$((write_err + 1))
						printf 'NODE\t%s\t%s\t%s\n' "$p_path" "$p_orig" "$p_last" >> "$tmp_state" 2>/dev/null || state_err=1
					fi
				fi
			fi
		done < "$WALT_STATE"
		if [ -n "$orph_mig" ] && [ -s "$orph_mig" ]; then
			while IFS="$tab" read -r tag p_path p_orig p_last; do
				[ "$tag" = "NODE" ] || continue
				cur="$(walt_norm_val "$(rd "$p_path")")"
				if [ -n "$cur" ] && [ "$cur" = "$p_last" ] && [ "$cur" != "$p_orig" ]; then
					if ! wr "$p_path" "$p_orig"; then
						write_err=$((write_err + 1))
						printf 'NODE\t%s\t%s\t%s\n' "$p_path" "$p_orig" "$p_last" >> "$tmp_state" 2>/dev/null || state_err=1
					fi
				fi
			done < "$orph_mig"
		fi
		[ -n "$orph_mig" ] && rm -f "$orph_mig" 2>/dev/null
	fi

	rm -f "$prof_file" "$WALT_RESTORE_INFO" 2>/dev/null
	if [ "$state_err" -ne 0 ] || ! mv -f "$tmp_state" "$WALT_STATE" 2>/dev/null; then
		rm -f "$tmp_state" 2>/dev/null
		klog "walt: failed to persist state ($WALT_MODE)"
		return 1
	fi
	if [ "$write_err" -gt 0 ]; then
		klog "walt: apply ($WALT_MODE) finished with write_err=$write_err"
		return 1
	fi
	klog "walt: applied ($WALT_MODE) nodes=$applied_cnt (p0=${gov0:-none} p6=${gov6:-none})"
	return 0
}

apply_walt() {
	walt_lock || { klog "walt: lock timeout, skipped"; return 1; }
	local rc=0
	apply_walt_locked || rc=$?
	walt_unlock
	return "$rc"
}

walt_check_pair() {
	local path="$1" cur="$2" target="$3"
	[ -n "$cur" ] || return 0
	WALT_AVAIL=$((WALT_AVAIL + 1))
	if walt_val_matches "$path" "$cur" "$target"; then
		WALT_MATCH=$((WALT_MATCH + 1))
	fi
}

walt_collect_status() {
	load_walt_conf
	local bid tab
	bid="$(walt_boot_id)"
	tab="$(printf '\t')"

	WALT_GOV0="$(rd /sys/devices/system/cpu/cpufreq/policy0/scaling_governor)"
	WALT_GOV6="$(rd /sys/devices/system/cpu/cpufreq/policy6/scaling_governor)"
	local p0_walt=0 p6_walt=0
	[ "$WALT_GOV0" = "walt" ] && p0_walt=1
	[ "$WALT_GOV6" = "walt" ] && p6_walt=1

	LV_P0_PL=""; LV_P0_HL=""; LV_P0_HF=""; LV_P0_HCF=""; LV_P0_RTG=""; LV_P0_UP=""; LV_P0_DN=""
	LV_P6_PL=""; LV_P6_HL=""; LV_P6_HF=""; LV_P6_RTG=""; LV_P6_UP=""; LV_P6_DN=""
	LV_CONS_PL=""; LV_UPMIG=""; LV_DNMIG=""; LV_IN_MS=""; LV_IN_FREQ=""; LV_SLIDE=""
	LV_UC_MIN=""; LV_UC_LS=""; LV_DISP_LS=""

	if [ "$p0_walt" -eq 1 ]; then
		LV_P0_PL="$(rd /sys/devices/system/cpu/cpufreq/policy0/walt/pl)"
		LV_P0_HL="$(rd /sys/devices/system/cpu/cpufreq/policy0/walt/hispeed_load)"
		LV_P0_HF="$(rd /sys/devices/system/cpu/cpufreq/policy0/walt/hispeed_freq)"
		LV_P0_HCF="$(rd /sys/devices/system/cpu/cpufreq/policy0/walt/hispeed_cond_freq)"
		LV_P0_RTG="$(rd /sys/devices/system/cpu/cpufreq/policy0/walt/rtg_boost_freq)"
		LV_P0_UP="$(rd /sys/devices/system/cpu/cpufreq/policy0/walt/up_rate_limit_us)"
		LV_P0_DN="$(rd /sys/devices/system/cpu/cpufreq/policy0/walt/down_rate_limit_us)"
	fi
	if [ "$p6_walt" -eq 1 ]; then
		LV_P6_PL="$(rd /sys/devices/system/cpu/cpufreq/policy6/walt/pl)"
		LV_P6_HL="$(rd /sys/devices/system/cpu/cpufreq/policy6/walt/hispeed_load)"
		LV_P6_HF="$(rd /sys/devices/system/cpu/cpufreq/policy6/walt/hispeed_freq)"
		LV_P6_RTG="$(rd /sys/devices/system/cpu/cpufreq/policy6/walt/rtg_boost_freq)"
		LV_P6_UP="$(rd /sys/devices/system/cpu/cpufreq/policy6/walt/up_rate_limit_us)"
		LV_P6_DN="$(rd /sys/devices/system/cpu/cpufreq/policy6/walt/down_rate_limit_us)"
	fi
	LV_CONS_PL="$(rd /proc/sys/walt/sched_conservative_pl)"
	# Only read sched_upmigrate/sched_downmigrate when efficiency mode is selected or tracked,
	# because reading those sysctls in 7.3 WALT latches use_cgroup_margin=2 if it was 0.
	if [ "$WALT_MODE" = "efficiency" ] || { walt_state_is_current_boot && { walt_state_lookup "/proc/sys/walt/sched_upmigrate" >/dev/null 2>&1 || walt_state_lookup "/proc/sys/walt/sched_downmigrate" >/dev/null 2>&1; }; }; then
		LV_UPMIG="$(walt_norm_val "$(rd /proc/sys/walt/sched_upmigrate)")"
		LV_DNMIG="$(walt_norm_val "$(rd /proc/sys/walt/sched_downmigrate)")"
	fi
	LV_IN_MS="$(rd /proc/sys/walt/input_boost/input_boost_ms)"
	LV_IN_FREQ="$(walt_norm_val "$(rd /proc/sys/walt/input_boost/input_boost_freq)")"
	LV_SLIDE="$(rd /proc/sys/fbg/slide_boost_enabled)"
	LV_UC_MIN="$(rd /dev/cpuctl/top-app/cpu.uclamp.min)"
	LV_UC_LS="$(rd /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive)"
	LV_DISP_LS="$(rd /dev/cpuctl/display/cpu.uclamp.latency_sensitive)"

	local perf_val
	WALT_PERF_HAL=0
	for perf_val in "$LV_P0_PL" "$LV_P6_PL" "$LV_P0_HL" "$LV_P0_UP" "$LV_UC_MIN"; do
		[ -n "$perf_val" ] && WALT_PERF_HAL=$((WALT_PERF_HAL + 1))
	done

	WALT_TRACKED=0; WALT_OWNED=0; WALT_OVERRIDDEN=0; WALT_LAST_PROFILE=""
	WALT_LAST_RESTORED=0; WALT_LAST_SKIPPED=0
	if walt_state_is_current_boot; then
		local tag f1 f2 f3 cur
		while IFS="$tab" read -r tag f1 f2 f3; do
			case "$tag" in
				PROFILE) WALT_LAST_PROFILE="$f1" ;;
				NODE)
					walt_is_perf_hal_node "$f1" && continue
					[ -r "$f1" ] || continue
					cur="$(walt_norm_val "$(rd "$f1")")"
					[ -n "$cur" ] || continue
					WALT_TRACKED=$((WALT_TRACKED + 1))
					if [ "$cur" = "$f3" ]; then
						WALT_OWNED=$((WALT_OWNED + 1))
					else
						WALT_OVERRIDDEN=$((WALT_OVERRIDDEN + 1))
					fi
					;;
			esac
		done < "$WALT_STATE"
	fi
	if [ -r "$WALT_RESTORE_INFO" ]; then
		local rbid="" rrest=0 rskip=0 rk rv
		while IFS="$tab" read -r rk rv; do
			case "$rk" in
				BOOT_ID) rbid="$rv" ;;
				RESTORED) rrest="$rv" ;;
				SKIPPED) rskip="$rv" ;;
			esac
		done < "$WALT_RESTORE_INFO"
		if [ "$rbid" = "$bid" ]; then
			case "$rrest" in ''|*[!0-9]*) rrest=0 ;; esac
			case "$rskip" in ''|*[!0-9]*) rskip=0 ;; esac
			WALT_LAST_RESTORED="$rrest"
			WALT_LAST_SKIPPED="$rskip"
		fi
	fi

	WALT_AVAIL=0; WALT_MATCH=0; WALT_EFF_STATE="system"
	if [ "$WALT_MODE" = "system" ]; then
		WALT_EFF_STATE="system"
	elif [ "$p0_walt" -eq 0 ] && [ "$p6_walt" -eq 0 ]; then
		WALT_EFF_STATE="unsupported"
	elif walt_profile_params "$WALT_MODE"; then
		if [ "$p0_walt" -eq 1 ]; then
			[ -n "$WP_P0_HF" ] && walt_check_pair "/sys/devices/system/cpu/cpufreq/policy0/walt/hispeed_freq" "$LV_P0_HF" "$WP_P0_HF"
			[ -n "$WP_P0_HCF" ] && walt_check_pair "/sys/devices/system/cpu/cpufreq/policy0/walt/hispeed_cond_freq" "$LV_P0_HCF" "$WP_P0_HCF"
			walt_check_pair "/sys/devices/system/cpu/cpufreq/policy0/walt/rtg_boost_freq" "$LV_P0_RTG" "$WP_P0_RTG"
			walt_check_pair "/sys/devices/system/cpu/cpufreq/policy0/walt/down_rate_limit_us" "$LV_P0_DN" "$WP_P0_DN"
		fi
		if [ "$p6_walt" -eq 1 ]; then
			walt_check_pair "/sys/devices/system/cpu/cpufreq/policy6/walt/hispeed_load" "$LV_P6_HL" "$WP_P6_HL"
			walt_check_pair "/sys/devices/system/cpu/cpufreq/policy6/walt/hispeed_freq" "$LV_P6_HF" "$WP_P6_HF"
			walt_check_pair "/sys/devices/system/cpu/cpufreq/policy6/walt/rtg_boost_freq" "$LV_P6_RTG" "$WP_P6_RTG"
			walt_check_pair "/sys/devices/system/cpu/cpufreq/policy6/walt/up_rate_limit_us" "$LV_P6_UP" "$WP_P6_UP"
			walt_check_pair "/sys/devices/system/cpu/cpufreq/policy6/walt/down_rate_limit_us" "$LV_P6_DN" "$WP_P6_DN"
		fi
		walt_check_pair "/proc/sys/walt/sched_conservative_pl" "$LV_CONS_PL" "$WP_CONS_PL"
		if [ -n "$WP_UPMIG" ] && is_uint "$LV_UPMIG"; then
			walt_check_pair "/proc/sys/walt/sched_upmigrate" "$LV_UPMIG" "$WP_UPMIG"
		fi
		if [ -n "$WP_DNMIG" ] && is_uint "$LV_DNMIG"; then
			walt_check_pair "/proc/sys/walt/sched_downmigrate" "$LV_DNMIG" "$WP_DNMIG"
		fi
		walt_check_pair "/proc/sys/walt/input_boost/input_boost_ms" "$LV_IN_MS" "$WP_IN_MS"
		[ -n "$WP_IN_FREQ" ] && walt_check_pair "/proc/sys/walt/input_boost/input_boost_freq" "$LV_IN_FREQ" "$WP_IN_FREQ"
		[ -n "$WP_SLIDE" ] && walt_check_pair "/proc/sys/fbg/slide_boost_enabled" "$LV_SLIDE" "$WP_SLIDE"
		walt_check_pair "/dev/cpuctl/top-app/cpu.uclamp.latency_sensitive" "$LV_UC_LS" "$WP_UC_LS"
		walt_check_pair "/dev/cpuctl/display/cpu.uclamp.latency_sensitive" "$LV_DISP_LS" "$WP_DISP_LS"

		if [ "$WALT_AVAIL" -eq 0 ]; then
			WALT_EFF_STATE="unsupported"
		elif [ "$WALT_MATCH" -eq "$WALT_AVAIL" ]; then
			WALT_EFF_STATE="applied"
		elif [ "$WALT_MATCH" -gt 0 ]; then
			WALT_EFF_STATE="partial"
		else
			WALT_EFF_STATE="overridden"
		fi
	fi
}

walt_status_json() {
	walt_collect_status
	printf '{"configured":"%s","effective_state":"%s","gov_p0":"%s","gov_p6":"%s","available":%d,"matched":%d,"perf_hal_managed":%d,"tracked":%d,"owned":%d,"overridden":%d,"last_profile":"%s","last_restored":%d,"last_skipped":%d,"live":{"p0_pl":"%s","p0_hl":"%s","p0_hf":"%s","p0_hcf":"%s","p0_rtg":"%s","p0_up":"%s","p0_down":"%s","p6_pl":"%s","p6_hl":"%s","p6_hf":"%s","p6_rtg":"%s","p6_up":"%s","p6_down":"%s","cons_pl":"%s","upmig":"%s","dnmig":"%s","input_ms":"%s","input_freq":"%s","slide_boost":"%s","uclamp_min":"%s","uclamp_ls":"%s","disp_ls":"%s"}}' \
		"$(json_esc "$WALT_MODE")" "$(json_esc "$WALT_EFF_STATE")" \
		"$(json_esc "$WALT_GOV0")" "$(json_esc "$WALT_GOV6")" \
		"$WALT_AVAIL" "$WALT_MATCH" "$WALT_PERF_HAL" "$WALT_TRACKED" "$WALT_OWNED" "$WALT_OVERRIDDEN" \
		"$(json_esc "$WALT_LAST_PROFILE")" "$WALT_LAST_RESTORED" "$WALT_LAST_SKIPPED" \
		"$(json_esc "$LV_P0_PL")" "$(json_esc "$LV_P0_HL")" "$(json_esc "$LV_P0_HF")" "$(json_esc "$LV_P0_HCF")" "$(json_esc "$LV_P0_RTG")" "$(json_esc "$LV_P0_UP")" "$(json_esc "$LV_P0_DN")" \
		"$(json_esc "$LV_P6_PL")" "$(json_esc "$LV_P6_HL")" "$(json_esc "$LV_P6_HF")" "$(json_esc "$LV_P6_RTG")" "$(json_esc "$LV_P6_UP")" "$(json_esc "$LV_P6_DN")" \
		"$(json_esc "$LV_CONS_PL")" "$(json_esc "$LV_UPMIG")" "$(json_esc "$LV_DNMIG")" "$(json_esc "$LV_IN_MS")" "$(json_esc "$LV_IN_FREQ")" "$(json_esc "$LV_SLIDE")" \
		"$(json_esc "$LV_UC_MIN")" "$(json_esc "$LV_UC_LS")" "$(json_esc "$LV_DISP_LS")"
}

profile_warning() {
	case "$2" in
		*'"effective_state":"applied"'*|*'"effective_state":"system"'*) ;;
		*) warn "$1 当前未完全匹配配置，请检查实际状态" ;;
	esac
}

cmd_walt_get() {
	local wjson
	wjson="$(walt_status_json)"
	load_walt_conf
	profile_warning WALT "$wjson"
	printf '{"ok":true,"walt_opt":%d,"walt_mode":"%s","walt":%s%s}\n' \
		"$WALT_OPT" "$(json_esc "$WALT_MODE")" "$wjson" "$(warning_json)"
}

cmd_walt_set() {
	local req="$1"
	case "$req" in
		walt_mode=*) req="${req#*=}" ;;
	esac
	case "$req" in
		system|powersave|balanced|efficiency|performance) ;;
		*) fail "invalid walt mode" ;;
	esac
	walt_lock || fail "调度锁繁忙，请稍后重试"
	load_tuning_conf
	WALT_MODE="$req"
	if [ "$WALT_MODE" = "system" ]; then
		WALT_OPT=0
	else
		WALT_OPT=1
	fi
	if ! save_tuning_conf; then
		walt_unlock
		fail "写入调度配置失败"
	fi
	if ! apply_walt_locked; then
		walt_unlock
		fail "应用调度参数失败"
	fi
	walt_unlock
	klog "walt mode updated: mode=$WALT_MODE"
	cmd_walt_get
}

# ---- UFS Read-Ahead & SCSI LUN Autosuspend (system / readahead / default / powersave) ----
# Never disables queue/iostats and never forces device power-off; skips any node whose
# original value cannot be reliably read for restoration.
ufs_lock() {
	mkdir -p "$DATA_DIR" 2>/dev/null || return 1
	UFS_LOCK_MODE=""
	UFS_LOCK_OWNER=""
	local flock_bin tries=0 owner="" cur_owner="" my_start="" my_owner="" tmp_owner=""
	local reclaim_dir="$UFS_LOCK_DIR.reclaim" stale_dir=""

	if flock_bin="$(walt_flock_bin)"; then
		( : >> "$UFS_LOCK_FILE" ) 2>/dev/null || return 1
		exec 8>>"$UFS_LOCK_FILE" || return 1
		while ! "$flock_bin" -n 8 8>&8 2>/dev/null; do
			tries=$((tries + 1))
			if [ "$tries" -ge 30 ]; then
				exec 8>&-
				return 1
			fi
			if ! sleep 0.1 2>/dev/null; then
				sleep 1
				tries=$((tries + 4))
			fi
		done
		UFS_LOCK_MODE="flock"
		return 0
	fi

	my_start="$(walt_pid_start "$$")" || my_start="0"
	my_owner="$(walt_boot_id):$$:$my_start"
	while ! mkdir "$UFS_LOCK_DIR" 2>/dev/null; do
		tries=$((tries + 1))
		owner="$(rd "$UFS_LOCK_DIR/owner")"
		if { [ -n "$owner" ] && walt_owner_is_stale "$owner"; } ||
		   { [ -z "$owner" ] && [ "$tries" -ge 10 ]; }; then
			if mkdir "$reclaim_dir" 2>/dev/null; then
				cur_owner="$(rd "$UFS_LOCK_DIR/owner")"
				stale_dir=""
				if { [ -n "$owner" ] && [ "$cur_owner" = "$owner" ]; } ||
				   { [ -z "$owner" ] && [ -z "$cur_owner" ]; }; then
					stale_dir="$UFS_LOCK_DIR.stale.$$"
					if mv "$UFS_LOCK_DIR" "$stale_dir" 2>/dev/null; then
						rm -rf "$stale_dir" 2>/dev/null
					else
						stale_dir=""
					fi
				fi
				rmdir "$reclaim_dir" 2>/dev/null || true
				if [ -n "$stale_dir" ] && [ "$tries" -lt 30 ]; then
					continue
				fi
			fi
		fi
		[ "$tries" -ge 30 ] && return 1
		if ! sleep 0.1 2>/dev/null; then
			sleep 1
			tries=$((tries + 4))
		fi
	done
	tmp_owner="$UFS_LOCK_DIR/.owner.$$"
	if ! printf '%s\n' "$my_owner" > "$tmp_owner" 2>/dev/null ||
	   ! mv -f "$tmp_owner" "$UFS_LOCK_DIR/owner" 2>/dev/null; then
		rm -f "$tmp_owner" 2>/dev/null
		rmdir "$UFS_LOCK_DIR" 2>/dev/null || true
		return 1
	fi
	UFS_LOCK_MODE="mkdir"
	UFS_LOCK_OWNER="$my_owner"
	return 0
}

ufs_unlock() {
	local flock_bin cur_owner
	if [ "$UFS_LOCK_MODE" = "flock" ]; then
		flock_bin="$(walt_flock_bin)" || flock_bin="flock"
		"$flock_bin" -u 8 8>&8 2>/dev/null || true
		exec 8>&-
	elif [ "$UFS_LOCK_MODE" = "mkdir" ] && [ -n "$UFS_LOCK_OWNER" ]; then
		cur_owner="$(rd "$UFS_LOCK_DIR/owner")"
		if [ "$cur_owner" = "$UFS_LOCK_OWNER" ]; then
			rm -f "$UFS_LOCK_DIR/owner" "$UFS_LOCK_DIR/.owner.$$" 2>/dev/null
			rmdir "$UFS_LOCK_DIR" 2>/dev/null || true
		fi
	fi
	UFS_LOCK_MODE=""
	UFS_LOCK_OWNER=""
}

ufs_state_is_current_boot() {
	local bid sbid
	[ -r "$UFS_STATE" ] || return 1
	bid="$(walt_boot_id)"
	sbid="$(awk -F'\t' '$1=="BOOT_ID"{print $2; exit}' "$UFS_STATE" 2>/dev/null)"
	[ -n "$bid" ] && [ "$bid" = "$sbid" ]
}

ufs_state_lookup() {
	local target_path="$1"
	[ -r "$UFS_STATE" ] || return 1
	awk -F'\t' -v p="$target_path" '$1=="NODE" && $2==p {print $3 "\t" $4; found=1; exit} END {exit !found}' "$UFS_STATE" 2>/dev/null
}

ufs_profile_params() {
	local mode="$1"
	UP_RA=""; UP_LUN0_MS=""; UP_OTHER_MS=""
	case "$mode" in
		readahead)
			UP_RA=128
			return 0
			;;
		default)
			# Matches existing addon boot defaults without disabling I/O stats.
			UP_RA=128; UP_LUN0_MS=6000; UP_OTHER_MS=1000
			return 0
			;;
		powersave)
			# Faster LUN0 autosuspend (reference ec6750a9b) without disabling I/O stats.
			UP_RA=128; UP_LUN0_MS=2000; UP_OTHER_MS=1000
			return 0
			;;
		*) return 1 ;;
	esac
}

ufs_node_valid_val() {
	local path="$1" val="$2"
	case "$path" in
		*/read_ahead_kb) is_uint "$val" ;;
		*/power/autosuspend_delay_ms) is_signed_int "$val" ;;
		*/power/control) case "$val" in auto|on) return 0 ;; *) return 1 ;; esac ;;
		*) return 1 ;;
	esac
}

ufs_apply_one_node() {
	# Args: path target has_prev tmp_state
	local path="$1" target="$2" has_prev="$3" tmp_state="$4"
	local tab prev old_orig="" old_last="" cur eff_orig after
	tab="$(printf '\t')"
	if [ "$has_prev" -eq 1 ]; then
		prev="$(ufs_state_lookup "$path" 2>/dev/null)" || prev=""
		if [ -n "$prev" ]; then
			IFS="$tab" read -r old_orig old_last <<EOF
$prev
EOF
		fi
	fi
	if [ ! -r "$path" ] || [ ! -w "$path" ]; then
		if [ -n "$old_last" ] && [ "$old_last" != "$old_orig" ]; then
			UFS_WRITE_ERR=$((UFS_WRITE_ERR + 1))
			printf 'NODE\t%s\t%s\t%s\n' "$path" "$old_orig" "$old_last" >> "$tmp_state" 2>/dev/null || UFS_STATE_ERR=1
		fi
		return 1
	fi
	cur="$(rd "$path")"
	if ! ufs_node_valid_val "$path" "$cur"; then
		if [ -n "$old_last" ] && [ "$old_last" != "$old_orig" ]; then
			UFS_WRITE_ERR=$((UFS_WRITE_ERR + 1))
			printf 'NODE\t%s\t%s\t%s\n' "$path" "$old_orig" "$old_last" >> "$tmp_state" 2>/dev/null || UFS_STATE_ERR=1
		fi
		return 1
	fi
	if [ -n "$old_last" ] && [ "$cur" = "$old_last" ]; then
		eff_orig="$old_orig"
	else
		eff_orig="$cur"
	fi
	if [ "$cur" = "$target" ]; then
		after="$cur"
	else
		if ! wr "$path" "$target"; then
			UFS_WRITE_ERR=$((UFS_WRITE_ERR + 1))
			if [ -n "$old_last" ] && [ "$cur" = "$old_last" ] && [ "$cur" != "$old_orig" ]; then
				printf 'NODE\t%s\t%s\t%s\n' "$path" "$old_orig" "$old_last" >> "$tmp_state" 2>/dev/null || UFS_STATE_ERR=1
			fi
			return 1
		fi
		after="$(rd "$path")"
		if ! ufs_node_valid_val "$path" "$after"; then
			UFS_WRITE_ERR=$((UFS_WRITE_ERR + 1))
			if [ -n "$old_last" ] && [ "$cur" = "$old_last" ] && [ "$cur" != "$old_orig" ]; then
				printf 'NODE\t%s\t%s\t%s\n' "$path" "$old_orig" "$old_last" >> "$tmp_state" 2>/dev/null || UFS_STATE_ERR=1
			fi
			return 1
		fi
	fi
	if [ "$after" = "$target" ]; then
		UFS_APPLIED_CNT=$((UFS_APPLIED_CNT + 1))
	fi
	if [ "$after" != "$eff_orig" ]; then
		printf 'NODE\t%s\t%s\t%s\n' "$path" "$eff_orig" "$after" >> "$tmp_state" 2>/dev/null || UFS_STATE_ERR=1
	fi
	return 0
}

apply_ufs_locked() {
	load_ufs_conf
	local bid tab
	bid="$(walt_boot_id)"
	tab="$(printf '\t')"

	if [ -e "$UFS_STATE" ] && ! ufs_state_is_current_boot; then
		rm -f "$UFS_STATE" "$UFS_RESTORE_INFO" 2>/dev/null
	fi

	if [ "$UFS_MODE" = "system" ]; then
		if ufs_state_is_current_boot; then
			local tag path orig last cur restored=0 skipped=0 failed=0 keep_err=0 pass
			local keep_tmp="$UFS_STATE.keep.$$"
			if ! : > "$keep_tmp" 2>/dev/null; then
				keep_tmp=""
				keep_err=1
			fi
			# Pass 1 restores power/control first (e.g., back to "on") before restoring delay_ms and read_ahead_kb.
			for pass in 1 2; do
				while IFS="$tab" read -r tag path orig last; do
					[ "$tag" = "NODE" ] || continue
					[ -n "$path" ] || continue
					case "$pass:$path" in
						1:*/power/control) ;;
						2:*/power/control) continue ;;
						1:*) continue ;;
						2:*) ;;
					esac
					if [ ! -r "$path" ] || [ ! -w "$path" ]; then
						failed=$((failed + 1))
						if [ -n "$keep_tmp" ]; then
							printf 'NODE\t%s\t%s\t%s\n' "$path" "$orig" "$last" >> "$keep_tmp" 2>/dev/null || keep_err=1
						else
							keep_err=1
						fi
						continue
					fi
					cur="$(rd "$path")"
					if ! ufs_node_valid_val "$path" "$cur" || ! ufs_node_valid_val "$path" "$orig"; then
						failed=$((failed + 1))
						if [ -n "$keep_tmp" ]; then
							printf 'NODE\t%s\t%s\t%s\n' "$path" "$orig" "$last" >> "$keep_tmp" 2>/dev/null || keep_err=1
						else
							keep_err=1
						fi
						continue
					fi
					if [ "$cur" = "$last" ]; then
						if [ "$cur" = "$orig" ] || wr "$path" "$orig"; then
							restored=$((restored + 1))
						else
							failed=$((failed + 1))
							if [ -n "$keep_tmp" ]; then
								printf 'NODE\t%s\t%s\t%s\n' "$path" "$orig" "$last" >> "$keep_tmp" 2>/dev/null || keep_err=1
							else
								keep_err=1
							fi
						fi
					else
						skipped=$((skipped + 1))
					fi
				done < "$UFS_STATE"
			done
			if [ "$failed" -gt 0 ] || [ "$keep_err" -ne 0 ]; then
				if [ "$keep_err" -eq 0 ] && [ -n "$keep_tmp" ] && [ -s "$keep_tmp" ]; then
					local rem_tmp="$UFS_STATE.tmp.$$"
					if { printf 'BOOT_ID\t%s\nPROFILE\t%s\nAPPLIED_AT\t%s\n' "$bid" "system" "$(date +%s 2>/dev/null || echo 0)" && cat "$keep_tmp"; } > "$rem_tmp" 2>/dev/null; then
						mv -f "$rem_tmp" "$UFS_STATE" 2>/dev/null || rm -f "$rem_tmp" 2>/dev/null
					else
						rm -f "$rem_tmp" 2>/dev/null
					fi
				fi
				[ -n "$keep_tmp" ] && rm -f "$keep_tmp" 2>/dev/null
				klog "ufs -> system partial failure: restored=$restored skipped=$skipped failed=$failed keep_err=$keep_err"
				return 1
			fi
			[ -n "$keep_tmp" ] && rm -f "$keep_tmp" 2>/dev/null
			rm -f "$UFS_STATE" 2>/dev/null
			local rtmp="$UFS_RESTORE_INFO.tmp.$$"
			printf 'BOOT_ID\t%s\nRESTORED\t%d\nSKIPPED\t%d\n' "$bid" "$restored" "$skipped" > "$rtmp" 2>/dev/null &&
				mv -f "$rtmp" "$UFS_RESTORE_INFO" 2>/dev/null || rm -f "$rtmp" 2>/dev/null
			klog "ufs -> system: restored=$restored skipped_overwritten=$skipped"
		fi
		return 0
	fi

	ufs_profile_params "$UFS_MODE" || return 1
	mkdir -p "$DATA_DIR" 2>/dev/null || return 1
	local tmp_state="$UFS_STATE.tmp.$$"
	local active_paths="$DATA_DIR/.ufs_paths.$$"
	if ! printf 'BOOT_ID\t%s\nPROFILE\t%s\nAPPLIED_AT\t%s\n' "$bid" "$UFS_MODE" "$(date +%s 2>/dev/null || echo 0)" > "$tmp_state" 2>/dev/null; then
		rm -f "$tmp_state" 2>/dev/null
		return 1
	fi
	if ! : > "$active_paths" 2>/dev/null; then
		rm -f "$tmp_state" "$active_paths" 2>/dev/null
		return 1
	fi

	local has_prev=0 _q _ra _lun _dl _ct _cur_dl _cur_ct _delay_ms
	UFS_WRITE_ERR=0; UFS_STATE_ERR=0; UFS_APPLIED_CNT=0
	ufs_state_is_current_boot && has_prev=1

	if [ -n "$UP_RA" ]; then
		for _q in /sys/block/sd*/queue; do
			[ -d "$_q" ] || continue
			[ -r "$_q/rotational" ] && [ "$(rd "$_q/rotational")" = "0" ] || continue
			_ra="$_q/read_ahead_kb"
			[ -r "$_ra" ] && [ -w "$_ra" ] || continue
			is_uint "$(rd "$_ra")" || continue
			printf '%s\n' "$_ra" >> "$active_paths" 2>/dev/null || UFS_STATE_ERR=1
			ufs_apply_one_node "$_ra" "$UP_RA" "$has_prev" "$tmp_state" || true
		done
	fi

	if [ -n "$UP_LUN0_MS" ] && [ -n "$UP_OTHER_MS" ]; then
		for _lun in /sys/bus/scsi/devices/0:0:0:*; do
			[ -d "$_lun/power" ] || continue
			_dl="$_lun/power/autosuspend_delay_ms"
			_ct="$_lun/power/control"
			[ -r "$_dl" ] && [ -w "$_dl" ] && [ -r "$_ct" ] && [ -w "$_ct" ] || continue
			_cur_dl="$(rd "$_dl")"
			_cur_ct="$(rd "$_ct")"
			is_signed_int "$_cur_dl" || continue
			case "$_cur_ct" in auto|on) ;; *) continue ;; esac
			if [ "${_lun##*/}" = "0:0:0:0" ]; then
				_delay_ms="$UP_LUN0_MS"
			else
				_delay_ms="$UP_OTHER_MS"
			fi
			printf '%s\n%s\n' "$_dl" "$_ct" >> "$active_paths" 2>/dev/null || UFS_STATE_ERR=1
			if ufs_apply_one_node "$_dl" "$_delay_ms" "$has_prev" "$tmp_state"; then
				ufs_apply_one_node "$_ct" "auto" "$has_prev" "$tmp_state" || true
			else
				# Keep any prior tracked control entry if delay write failed so restore stays intact.
				local prev_ct old_ct_orig="" old_ct_last=""
				if [ "$has_prev" -eq 1 ]; then
					prev_ct="$(ufs_state_lookup "$_ct" 2>/dev/null)" || prev_ct=""
					if [ -n "$prev_ct" ]; then
						IFS="$tab" read -r old_ct_orig old_ct_last <<EOF
$prev_ct
EOF
						if [ -n "$old_ct_last" ] && [ "$_cur_ct" = "$old_ct_last" ] && [ "$_cur_ct" != "$old_ct_orig" ]; then
							printf 'NODE\t%s\t%s\t%s\n' "$_ct" "$old_ct_orig" "$old_ct_last" >> "$tmp_state" 2>/dev/null || UFS_STATE_ERR=1
						fi
					fi
				fi
			fi
		done
	fi

	# Selectively restore any node modified earlier this boot that is no longer part of the active UFS profile.
	if [ "$has_prev" -eq 1 ]; then
		local tag p_path p_orig p_last cur pass
		for pass in 1 2; do
			while IFS="$tab" read -r tag p_path p_orig p_last; do
				[ "$tag" = "NODE" ] || continue
				case "$pass:$p_path" in
					1:*/power/control) ;;
					2:*/power/control) continue ;;
					1:*) continue ;;
					2:*) ;;
				esac
				awk -v p="$p_path" '$0==p{found=1;exit} END{exit !found}' "$active_paths" 2>/dev/null && continue
				if [ ! -r "$p_path" ] || [ ! -w "$p_path" ]; then
					UFS_WRITE_ERR=$((UFS_WRITE_ERR + 1))
					printf 'NODE\t%s\t%s\t%s\n' "$p_path" "$p_orig" "$p_last" >> "$tmp_state" 2>/dev/null || UFS_STATE_ERR=1
					continue
				fi
				cur="$(rd "$p_path")"
				if ! ufs_node_valid_val "$p_path" "$cur" || ! ufs_node_valid_val "$p_path" "$p_orig"; then
					UFS_WRITE_ERR=$((UFS_WRITE_ERR + 1))
					printf 'NODE\t%s\t%s\t%s\n' "$p_path" "$p_orig" "$p_last" >> "$tmp_state" 2>/dev/null || UFS_STATE_ERR=1
					continue
				fi
				if [ "$cur" = "$p_last" ] && [ "$cur" != "$p_orig" ]; then
					if ! wr "$p_path" "$p_orig"; then
						UFS_WRITE_ERR=$((UFS_WRITE_ERR + 1))
						printf 'NODE\t%s\t%s\t%s\n' "$p_path" "$p_orig" "$p_last" >> "$tmp_state" 2>/dev/null || UFS_STATE_ERR=1
					fi
				fi
			done < "$UFS_STATE"
		done
	fi

	rm -f "$active_paths" "$UFS_RESTORE_INFO" 2>/dev/null
	if [ "$UFS_STATE_ERR" -ne 0 ] || ! mv -f "$tmp_state" "$UFS_STATE" 2>/dev/null; then
		rm -f "$tmp_state" 2>/dev/null
		klog "ufs: failed to persist state ($UFS_MODE)"
		return 1
	fi
	if [ "$UFS_WRITE_ERR" -gt 0 ]; then
		klog "ufs: apply ($UFS_MODE) finished with write_err=$UFS_WRITE_ERR"
		return 1
	fi
	klog "ufs: applied ($UFS_MODE) nodes=$UFS_APPLIED_CNT"
	return 0
}

apply_ufs() {
	ufs_lock || { klog "ufs: lock timeout, skipped"; return 1; }
	local rc=0
	apply_ufs_locked || rc=$?
	ufs_unlock
	return "$rc"
}

ufs_collect_status() {
	load_ufs_conf
	local bid tab
	bid="$(walt_boot_id)"
	tab="$(printf '\t')"

	UFS_AVAIL=0; UFS_MATCH=0
	UFS_RA_AVAIL=0; UFS_RA_MATCH=0
	UFS_LUN_AVAIL=0; UFS_LUN_MATCH=0
	UFS_LV_RA=""; UFS_LV_LUN0_DL=""; UFS_LV_LUN0_CT=""
	UFS_LV_OTHER_DL=""; UFS_LV_OTHER_CT=""; UFS_LV_IOSTATS=""

	local want_ra="" want_l0="" want_lo=""
	if ufs_profile_params "$UFS_MODE"; then
		want_ra="$UP_RA"
		want_l0="$UP_LUN0_MS"
		want_lo="$UP_OTHER_MS"
	fi

	local _q _ra _v _io _ra_cnt=0 _ra_mix=0
	for _q in /sys/block/sd*/queue; do
		[ -d "$_q" ] || continue
		[ -r "$_q/rotational" ] && [ "$(rd "$_q/rotational")" = "0" ] || continue
		if [ -z "$UFS_LV_IOSTATS" ] && [ -r "$_q/iostats" ]; then
			UFS_LV_IOSTATS="$(rd "$_q/iostats")"
		fi
		_ra="$_q/read_ahead_kb"
		[ -r "$_ra" ] && [ -w "$_ra" ] || continue
		_v="$(rd "$_ra")"
		is_uint "$_v" || continue
		_ra_cnt=$((_ra_cnt + 1))
		if [ -z "$UFS_LV_RA" ]; then
			UFS_LV_RA="$_v"
		elif [ "$UFS_LV_RA" != "$_v" ]; then
			_ra_mix=1
		fi
		if [ -n "$want_ra" ]; then
			UFS_RA_AVAIL=$((UFS_RA_AVAIL + 1))
			UFS_AVAIL=$((UFS_AVAIL + 1))
			if [ "$_v" = "$want_ra" ]; then
				UFS_RA_MATCH=$((UFS_RA_MATCH + 1))
				UFS_MATCH=$((UFS_MATCH + 1))
			fi
		fi
	done
	if [ "$_ra_mix" -eq 1 ] && [ -n "$UFS_LV_RA" ]; then
		UFS_LV_RA="mixed(${UFS_LV_RA}..)"
	fi

	local _lun _dl _ct _vdl _vct _od_mix=0 _oc_mix=0 _want_ms
	for _lun in /sys/bus/scsi/devices/0:0:0:*; do
		[ -d "$_lun/power" ] || continue
		_dl="$_lun/power/autosuspend_delay_ms"
		_ct="$_lun/power/control"
		[ -r "$_dl" ] && [ -w "$_dl" ] && [ -r "$_ct" ] && [ -w "$_ct" ] || continue
		_vdl="$(rd "$_dl")"
		_vct="$(rd "$_ct")"
		is_signed_int "$_vdl" || continue
		case "$_vct" in auto|on) ;; *) continue ;; esac
		if [ "${_lun##*/}" = "0:0:0:0" ]; then
			UFS_LV_LUN0_DL="$_vdl"
			UFS_LV_LUN0_CT="$_vct"
			_want_ms="$want_l0"
		else
			if [ -z "$UFS_LV_OTHER_DL" ]; then
				UFS_LV_OTHER_DL="$_vdl"
			elif [ "$UFS_LV_OTHER_DL" != "$_vdl" ]; then
				_od_mix=1
			fi
			if [ -z "$UFS_LV_OTHER_CT" ]; then
				UFS_LV_OTHER_CT="$_vct"
			elif [ "$UFS_LV_OTHER_CT" != "$_vct" ]; then
				_oc_mix=1
			fi
			_want_ms="$want_lo"
		fi
		if [ -n "$_want_ms" ]; then
			UFS_LUN_AVAIL=$((UFS_LUN_AVAIL + 2))
			UFS_AVAIL=$((UFS_AVAIL + 2))
			if [ "$_vdl" = "$_want_ms" ]; then
				UFS_LUN_MATCH=$((UFS_LUN_MATCH + 1))
				UFS_MATCH=$((UFS_MATCH + 1))
			fi
			if [ "$_vct" = "auto" ]; then
				UFS_LUN_MATCH=$((UFS_LUN_MATCH + 1))
				UFS_MATCH=$((UFS_MATCH + 1))
			fi
		fi
	done
	[ "$_od_mix" -eq 1 ] && [ -n "$UFS_LV_OTHER_DL" ] && UFS_LV_OTHER_DL="mixed(${UFS_LV_OTHER_DL}..)"
	[ "$_oc_mix" -eq 1 ] && [ -n "$UFS_LV_OTHER_CT" ] && UFS_LV_OTHER_CT="mixed"

	UFS_TRACKED=0; UFS_OWNED=0; UFS_OVERRIDDEN=0; UFS_LAST_PROFILE=""
	UFS_LAST_RESTORED=0; UFS_LAST_SKIPPED=0
	if ufs_state_is_current_boot; then
		local tag f1 f2 f3 cur
		while IFS="$tab" read -r tag f1 f2 f3; do
			case "$tag" in
				PROFILE) UFS_LAST_PROFILE="$f1" ;;
				NODE)
					[ -r "$f1" ] || continue
					cur="$(rd "$f1")"
					[ -n "$cur" ] || continue
					UFS_TRACKED=$((UFS_TRACKED + 1))
					if [ "$cur" = "$f3" ]; then
						UFS_OWNED=$((UFS_OWNED + 1))
					else
						UFS_OVERRIDDEN=$((UFS_OVERRIDDEN + 1))
					fi
					;;
			esac
		done < "$UFS_STATE"
	fi
	if [ -r "$UFS_RESTORE_INFO" ]; then
		local rbid="" rrest=0 rskip=0 rk rv
		while IFS="$tab" read -r rk rv; do
			case "$rk" in
				BOOT_ID) rbid="$rv" ;;
				RESTORED) rrest="$rv" ;;
				SKIPPED) rskip="$rv" ;;
			esac
		done < "$UFS_RESTORE_INFO"
		if [ "$rbid" = "$bid" ]; then
			case "$rrest" in ''|*[!0-9]*) rrest=0 ;; esac
			case "$rskip" in ''|*[!0-9]*) rskip=0 ;; esac
			UFS_LAST_RESTORED="$rrest"
			UFS_LAST_SKIPPED="$rskip"
		fi
	fi

	UFS_EFF_STATE="system"
	if [ "$UFS_MODE" = "system" ]; then
		UFS_EFF_STATE="system"
	elif [ "$UFS_AVAIL" -eq 0 ]; then
		UFS_EFF_STATE="unsupported"
	elif [ "$UFS_MATCH" -eq "$UFS_AVAIL" ]; then
		UFS_EFF_STATE="applied"
	elif [ "$UFS_MATCH" -gt 0 ]; then
		UFS_EFF_STATE="partial"
	else
		UFS_EFF_STATE="overridden"
	fi
}

ufs_status_json() {
	ufs_collect_status
	printf '{"configured":"%s","effective_state":"%s","available":%d,"matched":%d,"ra_avail":%d,"ra_matched":%d,"lun_avail":%d,"lun_matched":%d,"tracked":%d,"owned":%d,"overridden":%d,"last_profile":"%s","last_restored":%d,"last_skipped":%d,"live":{"ra_sample":"%s","lun0_delay":"%s","lun0_ctrl":"%s","lun_other_delay":"%s","lun_other_ctrl":"%s","iostats":"%s"}}' \
		"$(json_esc "$UFS_MODE")" "$(json_esc "$UFS_EFF_STATE")" \
		"$UFS_AVAIL" "$UFS_MATCH" "$UFS_RA_AVAIL" "$UFS_RA_MATCH" "$UFS_LUN_AVAIL" "$UFS_LUN_MATCH" \
		"$UFS_TRACKED" "$UFS_OWNED" "$UFS_OVERRIDDEN" \
		"$(json_esc "$UFS_LAST_PROFILE")" "$UFS_LAST_RESTORED" "$UFS_LAST_SKIPPED" \
		"$(json_esc "$UFS_LV_RA")" "$(json_esc "$UFS_LV_LUN0_DL")" "$(json_esc "$UFS_LV_LUN0_CT")" \
		"$(json_esc "$UFS_LV_OTHER_DL")" "$(json_esc "$UFS_LV_OTHER_CT")" "$(json_esc "$UFS_LV_IOSTATS")"
}

cmd_ufs_get() {
	local ujson
	ujson="$(ufs_status_json)"
	load_ufs_conf
	profile_warning UFS "$ujson"
	printf '{"ok":true,"ufs_mode":"%s","ufs":%s%s}\n' "$(json_esc "$UFS_MODE")" "$ujson" "$(warning_json)"
}

cmd_ufs_set() {
	local req="$1"
	case "$req" in
		ufs_mode=*) req="${req#*=}" ;;
	esac
	case "$req" in
		system|readahead|default|powersave) ;;
		*) fail "invalid ufs mode" ;;
	esac
	walt_lock || fail "调优锁繁忙，请稍后重试"
	load_tuning_conf
	UFS_MODE="$req"
	if ! save_tuning_conf; then
		walt_unlock
		fail "写入 UFS 配置失败"
	fi
	walt_unlock
	if ! apply_ufs; then
		fail "应用 UFS 参数失败"
	fi
	klog "ufs mode updated: mode=$UFS_MODE"
	cmd_ufs_get
}

# Only explicit manual actions may drain the GPU. Boot/watchdog keep the deferred ABI.
GPU_UV_NODE=/sys/class/kgsl/kgsl-3d0/bushi_gpu_uv
GPU_UV_APPLY="${GPU_UV_NODE}_apply"

GPU_BOOT_FILE="$DATA_DIR/.gpu_boot"

gpu_uv_read() {
	local raw line
	GPU_UV_SUPPORTED=0 GPU_UV_ACTIVE=0 GPU_UV_REQUESTED=0 GPU_UV_MAX=0
	GPU_UV_PENDING=0 GPU_UV_ROLLBACKS=0 GPU_UV_TABLE=""
	[ -e "$GPU_UV_NODE" ] || return 0
	raw="$(cat "$GPU_UV_NODE" 2>/dev/null)" || return 1
	line="$(printf '%s\n' "$raw" | head -n 1)"
	case "$line" in
		'supported=0 active=0 requested=0 max_step=0 pending=0 rollbacks=0') [ "$line" = "$raw" ]; return $? ;;
		'supported=1 active='[0-6]' requested='[0-6]' max_step='[1-6]' pending='[01]' rollbacks='*) ;;
		*) return 1 ;;
	esac
	GPU_UV_ACTIVE="${line#* active=}"
	GPU_UV_ACTIVE="${GPU_UV_ACTIVE%% *}"
	GPU_UV_REQUESTED="${line#* requested=}"
	GPU_UV_REQUESTED="${GPU_UV_REQUESTED%% *}"
	GPU_UV_MAX="${line#* max_step=}"
	GPU_UV_MAX="${GPU_UV_MAX%% *}"
	GPU_UV_PENDING="${line#* pending=}"
	GPU_UV_PENDING="${GPU_UV_PENDING%% *}"
	GPU_UV_ROLLBACKS="${line#* rollbacks=}"
	case "$GPU_UV_ROLLBACKS" in ''|*[!0-9]*|0?*|???????????*) return 1 ;; esac
	if [ "${#GPU_UV_ROLLBACKS}" -eq 10 ] && [ "$GPU_UV_ROLLBACKS" \> 4294967295 ]; then
		return 1
	fi
	[ "$GPU_UV_ACTIVE" -le "$GPU_UV_MAX" ] && [ "$GPU_UV_REQUESTED" -le "$GPU_UV_MAX" ] || return 1
	if [ "$GPU_UV_ACTIVE" != "$GPU_UV_REQUESTED" ]; then
		[ "$GPU_UV_PENDING" = 1 ] || return 1
	elif [ "$GPU_UV_PENDING" = 1 ]; then
		[ "$GPU_UV_REQUESTED" = 0 ] && [ "$GPU_UV_ROLLBACKS" != 0 ] || return 1
	fi
	# Preserve kHz and ARC indices as reported. The original one-step ABI had no rows.
	GPU_UV_TABLE="$(printf '%s\n' "$raw" | awk '
		NR == 1 { next }
		!/^([0-9]+|lvl[0-9]*)@[0-9]+ stock=[0-9]+ target=[0-9]+$/ { exit 1 }
		{ if (NR > 2) printf "\\n"; printf "%s", $0 }
	')" || return 1
	[ "$GPU_UV_MAX" = 1 ] || [ -n "$GPU_UV_TABLE" ] || return 1
	GPU_UV_SUPPORTED=1
}

gpu_uv_can_step() {
	[ "$GPU_UV_SUPPORTED" = 1 ] && [ -w "$GPU_UV_NODE" ] &&
		[ "$GPU_UV_ROLLBACKS" = 0 ] && [ "$GPU_UV_PENDING" = 0 ] &&
		supported && enabled "$MODDIR" && release_matches
}

gpu_boot_read() {
	GPU_BOOT_STEP=0 GPU_BOOT_ID="" GPU_BOOT_STATE="" GPU_BOOT_TIME=0
	[ -e "$GPU_BOOT_FILE" ] || return 0
	[ ! -L "$GPU_BOOT_FILE" ] && [ -f "$GPU_BOOT_FILE" ] &&
		read -r GPU_BOOT_STEP GPU_BOOT_ID GPU_BOOT_STATE GPU_BOOT_TIME < "$GPU_BOOT_FILE" || return 1
	case "$GPU_BOOT_STEP:$GPU_BOOT_STATE" in [1-6]:armed|[1-6]:pending|[1-6]:observed|[1-6]:verified) ;; *) return 1 ;; esac
	case "$GPU_BOOT_ID" in ''|*[!0-9a-f-]*) return 1 ;; esac
	is_uint "$GPU_BOOT_TIME"
}

gpu_boot_save() {
	local bid now tmp="$GPU_BOOT_FILE.$$"
	if [ "$1" = 0 ]; then
		rm -f "$GPU_BOOT_FILE" || return 1
	else
		bid="$(sys_boot_id)"
		case "$bid" in ''|unknown) return 1 ;; esac
		now="$(awk '{print int($1)}' /proc/uptime)" && is_uint "$now" || return 1
		printf '%s %s %s %s\n' "$1" "$bid" "$2" "$now" > "$tmp" &&
			mv -f "$tmp" "$GPU_BOOT_FILE" || { rm -f "$tmp"; return 1; }
	fi
	# A cold boot or fault can occur as soon as the sysfs write returns.
	sync || return 1
	gpu_boot_read && [ "$GPU_BOOT_STEP" = "$1" ]
}

gpu_uv_json() {
	local can_step=0 can_reset=0 immediate=0
	[ -w "$GPU_UV_APPLY" ] && immediate=1
	gpu_boot_read || GPU_BOOT_STEP=0
	case "$GPU_BOOT_STATE" in pending|observed) warn "开机档位正在等待稳定性确认" ;; esac
	if gpu_uv_can_step && { [ "$GPU_UV_MAX" -gt 1 ] || [ "$GPU_UV_ACTIVE" = 0 ]; }; then
		can_step=1
	fi
	[ -w "$GPU_UV_NODE" ] && [ "$GPU_UV_REQUESTED" != 0 ] && can_reset=1
	[ "$GPU_UV_PENDING" = 0 ] || warn "等待 GPU 自然冷启动确认，尚未生效"
	[ "$GPU_UV_ROLLBACKS" = 0 ] || warn "GPU 故障已触发回滚，本次启动锁定"
	printf '{"ok":true,"supported":%s,"active":%s,"requested":%s,"max_step":%s,"pending":%s,"rollbacks":%s,"can_step":%s,"can_reset":%s,"immediate":%s,"table":"%s","boot_step":%s%s}\n' \
		"$GPU_UV_SUPPORTED" "$GPU_UV_ACTIVE" "$GPU_UV_REQUESTED" "$GPU_UV_MAX" "$GPU_UV_PENDING" "$GPU_UV_ROLLBACKS" "$can_step" "$can_reset" "$immediate" "$GPU_UV_TABLE" "$GPU_BOOT_STEP" "$(warning_json)"
}

gpu_request() {
	local target="$1" request=reset
	if [ "$target" != 0 ]; then
		gpu_uv_can_step && [ "$target" -le "$GPU_UV_MAX" ] || return 1
		request="step $target"
	fi
	if [ "$2" = manual ] && [ -e "$GPU_UV_APPLY" ]; then
		wr "$GPU_UV_APPLY" "$request" && gpu_uv_read &&
			[ "$GPU_UV_SUPPORTED" = 1 ] && [ "$GPU_UV_PENDING" = 0 ] &&
			[ "$GPU_UV_ACTIVE" = "$target" ] && [ "$GPU_UV_REQUESTED" = "$target" ] &&
			{ [ "$target" = 0 ] || [ "$GPU_UV_ROLLBACKS" = 0 ]; }
		return $?
	fi
	wr "$GPU_UV_NODE" "$request" && gpu_uv_read &&
		[ "$GPU_UV_SUPPORTED" = 1 ] && [ "$GPU_UV_REQUESTED" = "$target" ] &&
		{ [ "$target" = 0 ] || [ "$GPU_UV_ROLLBACKS" = 0 ]; }
}

cmd_gpu_uv_set() {
	local target
	case "$1" in
		step)
			[ "$#" = 3 ] && [ "$3" = confirm ] || fail "需要确认 GPU 档位"
			case "$2" in [1-6]) target="$2" ;; *) fail "GPU 档位无效" ;; esac ;;
		reset)
			[ "$#" = 1 ] || fail "GPU 重置参数无效"
			target=0 ;;
		*) fail "GPU 请求无效" ;;
	esac
	if [ "$target" = 0 ]; then
		gpu_boot_save 0 || fail "关闭 GPU 开机应用失败"
	fi
	gpu_uv_read && [ "$GPU_UV_SUPPORTED" = 1 ] || fail "GPU 降压不可用"
	if [ "$target" != 0 ]; then
		gpu_uv_can_step && [ "$target" -le "$GPU_UV_MAX" ] || fail "GPU 档位不可用或仍在等待确认"
		if [ -e "$GPU_BOOT_FILE" ]; then
			gpu_boot_save 0 || fail "无法撤销之前的开机档位"
			warn "手动更改档位已关闭开机应用"
		fi
	fi
	if ! gpu_request "$target" manual; then
		# Never retry an undervolt. Leave stock queued even if the GPU is busy.
		gpu_request 0 || fail "GPU 切换失败，恢复原厂未确认"
		if [ "$GPU_UV_PENDING" = 1 ]; then
			fail "GPU 切换未完成，已请求恢复原厂，等待固件确认"
		fi
		fail "GPU 切换未完成，已读回原厂档位"
	fi
	gpu_uv_json
}

cmd_gpu_uv_boot() {
	[ "$#" = 2 ] && [ "$2" = confirm ] || fail "需要明确确认 GPU 开机应用"
	case "$1" in
		0) gpu_boot_save 0 || fail "关闭 GPU 开机应用失败"
			gpu_uv_read || fail "开机应用已关闭，GPU 状态不可读" ;;
		[1-6])
			gpu_uv_read && gpu_uv_can_step && [ "$1" -le "$GPU_UV_MAX" ] || fail "GPU 档位不可用或仍在等待确认"
			daemon_running >/dev/null || fail "GPU 保护进程未运行"
			gpu_boot_save "$1" armed || { gpu_boot_save 0; fail "保存 GPU 开机档位失败"; }
			warn "仅在下次正常重启后尝试，等待 GPU 冷启动确认" ;;
		*) fail "GPU 开机档位无效" ;;
	esac
	gpu_uv_json
}

gpu_boot_cancel() {
	klog "gpu: $1，关闭开机应用"
	gpu_boot_save 0 || klog "gpu: 清除开机档位失败"
	if [ -w "$GPU_UV_NODE" ]; then
		gpu_request 0 || klog "gpu: 恢复原厂未确认"
	fi
	return 1
}

# Never infer a clean restart from the absence of a panic string.
gpu_boot_apply() {
	local reason
	[ -e "$GPU_BOOT_FILE" ] || return 0
	gpu_boot_read || { gpu_boot_cancel "开机记录无效"; return 1; }
	[ "$GPU_BOOT_ID" != "$(sys_boot_id)" ] || return 0
	case "$GPU_BOOT_STATE" in
		pending|observed) gpu_boot_cancel "上次尝试未确认"; return 1 ;;
	esac
	reason="$(getprop sys.boot.reason)"
	[ -n "$reason" ] || reason="$(getprop ro.boot.bootreason)"
	while :; do
		case "$reason" in
			*,|*' ') reason="${reason%?}" ;;
			*) break ;;
		esac
	done
	case "$reason" in
		reboot|normal|reboot,normal|reboot,userrequested|reboot,shell|reboot,adb|reboot,ota|shutdown,userrequested|cold|cold,powerkey|reboot,cold|powerkey) ;;
		*) gpu_boot_cancel "异常或未知重启原因 ${reason:-empty}"; return 1 ;;
	esac
	if ! gpu_uv_read || ! gpu_uv_can_step || [ "$GPU_BOOT_STEP" -gt "$GPU_UV_MAX" ] || [ "$GPU_UV_ACTIVE" != 0 ]; then
		gpu_boot_cancel "当前 GPU 或内核不满足开机条件"; return 1
	fi
	if [ -e "$GPU_UV_APPLY" ]; then
		gpu_boot_save "$GPU_BOOT_STEP" pending && gpu_request "$GPU_BOOT_STEP" manual ||
			{ gpu_boot_cancel "提交档位失败"; return 1; }
		klog "gpu: 已即时应用开机档位 $GPU_BOOT_STEP，进入 120s 稳定性观察"
	else
		gpu_boot_save "$GPU_BOOT_STEP" pending && gpu_request "$GPU_BOOT_STEP" ||
			{ gpu_boot_cancel "提交档位失败"; return 1; }
		klog "gpu: 已提交档位 $GPU_BOOT_STEP，等待自然冷启动"
	fi
}

gpu_boot_watch() {
	local now elapsed
	[ -e "$GPU_BOOT_FILE" ] || return 0
	gpu_boot_read && gpu_uv_read && [ "$GPU_UV_SUPPORTED" = 1 ] && [ "$GPU_UV_ROLLBACKS" = 0 ] ||
		{ gpu_boot_cancel "失去状态或发生故障"; return 1; }
	[ "$GPU_BOOT_STATE" != armed ] || return 0
	[ "$GPU_BOOT_ID" = "$(sys_boot_id)" ] && [ "$GPU_UV_REQUESTED" = "$GPU_BOOT_STEP" ] ||
		{ gpu_boot_cancel "请求已失效"; return 1; }
	[ "$GPU_BOOT_STATE" != verified ] || return 0
	now="$(awk '{print int($1)}' /proc/uptime)" && is_uint "$now" || return 1
	elapsed=$((now - GPU_BOOT_TIME))
	if [ "$GPU_UV_PENDING" = 0 ] && [ "$GPU_UV_ACTIVE" = "$GPU_BOOT_STEP" ]; then
		if [ "$GPU_BOOT_STATE" = pending ]; then
			gpu_boot_save "$GPU_BOOT_STEP" observed || { gpu_boot_cancel "记录 GPU 确认失败"; return 1; }
			return 0
		fi
		[ "$elapsed" -ge 120 ] || return 0
		gpu_boot_save "$GPU_BOOT_STEP" verified || { gpu_boot_cancel "确认记录失败"; return 1; }
		klog "gpu: 已确认档位 $GPU_BOOT_STEP"
	elif [ "$GPU_BOOT_STATE" = observed ] || [ "$elapsed" -ge 300 ]; then
		gpu_boot_cancel "确认丢失或等待超时"; return 1
	fi
}

vm_value() {
	local v
	v="$(rd "/proc/sys/vm/$1")"
	case "$v" in ''|*[!0-9]*) echo null ;; *) echo "$v" ;; esac
}

cmd_tuning_get() {
	load_tuning_conf
	detect_memcomp_tier
	local flag has_mc=0
	[ -d /sys/kernel/mm/memcomp ] && has_mc=1
	local cur_ks cur_ds cur_mp cur_rc cur_dd
	if [ -r /sys/module/memcomp/parameters/kswapd_swappiness ]; then
		cur_ks="$(rd /sys/module/memcomp/parameters/kswapd_swappiness)"
		cur_ds="$(rd /sys/module/memcomp/parameters/direct_swappiness)"
		cur_mp="$(rd /sys/module/memcomp/parameters/max_stored_pct)"
	elif [ -r /sys/kernel/mm/memcomp/kswapd_swappiness ]; then
		cur_ks="$(rd /sys/kernel/mm/memcomp/kswapd_swappiness)"
		cur_ds="$(rd /sys/kernel/mm/memcomp/direct_swappiness)"
		cur_mp="$(rd /sys/kernel/mm/memcomp/max_comp_pct)"
	else
		cur_ks="$(rd /proc/sys/vm/swappiness)"
		cur_ds=""; cur_mp=""
	fi
	if [ -r /sys/kernel/mm/memcomp/recomp_enable ]; then
		cur_rc="$(rd /sys/kernel/mm/memcomp/recomp_enable)"
	elif [ -r /sys/kernel/mm/memcomp/recomp ]; then
		cur_rc="$(rd /sys/kernel/mm/memcomp/recomp)"
	else
		cur_rc=""
	fi
	if [ -r /sys/kernel/mm/memcomp/dedup_enable ]; then
		cur_dd="$(rd /sys/kernel/mm/memcomp/dedup_enable)"
	elif [ -r /sys/kernel/mm/memcomp/dedup ]; then
		cur_dd="$(rd /sys/kernel/mm/memcomp/dedup)"
	else
		cur_dd=""
	fi
	local has_pt=0 cur_pt=null
	if [ -r /proc/sys/vm/ptshare_auto ]; then
		has_pt=1
		cur_pt="$(rd /proc/sys/vm/ptshare_auto)"
		case "$cur_pt" in 0|1) ;; *) cur_pt=null ;; esac
	fi
	for flag in "$cur_rc" "$cur_dd"; do
		case "$flag" in 0|1|Y|N|y|n) ;; *) warn "部分压缩开关无法读回"; break ;; esac
	done
	case "$cur_rc" in Y|y) cur_rc=1 ;; N|n) cur_rc=0 ;; esac
	case "$cur_dd" in Y|y) cur_dd=1 ;; N|n) cur_dd=0 ;; esac
	memcomp_collect_status
	local wjson ujson sjson ts
	wjson="$(walt_status_json)"
	ujson="$(ufs_status_json)"
	profile_warning WALT "$wjson"
	profile_warning UFS "$ujson"
	sjson="$(deep_sleep_status_json)"
	ts="$(date +%s 2>/dev/null || echo 0)"
	is_uint "$ts" || ts=0
	printf '{"ok":true,"sample_ts":%s,"has_memcomp":%d,"has_ptshare":%d,"ram_gb":%d,"rec_ks":%d,"rec_ds":%d,"rec_mp":%d,"kswapd_swappiness":%s,"direct_swappiness":%s,"max_comp_pct":%s,"recomp":%s,"dedup":%s,"mc_algo":"%s","mc_boot_compressor":"%s","mc_boot_supported":%d,"mc_boot_state":"%s","mc_next_compressor":"%s","mc_reboot_pending":%d,"watermark_scale_factor":%s,"vfs_cache_pressure":%s,"dirty_ratio":%s,"dirty_background_ratio":%s,"compaction_proactiveness":%s,"walt_opt":%d,"walt_mode":"%s","walt":%s,"ufs_mode":"%s","ufs":%s,"deep_sleep_sync":%d,"deep_sleep":%s,"art_isa_opt":%d,"ptshare_auto":%s%s}\n' \
		"$ts" "$has_mc" "$has_pt" "$MC_RAM_GB" "$MC_REC_KS" "$MC_REC_DS" "$MC_REC_MP" \
		"$(json_uint_or_null "$cur_ks")" \
		"$(json_uint_or_null "$cur_ds")" \
		"$(json_uint_or_null "$cur_mp")" \
		"$(json_uint_or_null "$cur_rc")" \
		"$(json_uint_or_null "$cur_dd")" \
		"$(json_esc "$MC_ALGO")" "$(json_esc "$MC_BOOT_COMP")" "$MC_BOOT_SUPPORTED" "$(json_esc "$MC_BOOT_STATE")" "$(json_esc "$MC_NEXT_COMP")" "$MC_REBOOT_PENDING" \
		"$(vm_value watermark_scale_factor "$WATERMARK_SCALE_FACTOR")" \
		"$(vm_value vfs_cache_pressure "$VFS_CACHE_PRESSURE")" \
		"$(vm_value dirty_ratio "$DIRTY_RATIO")" \
		"$(vm_value dirty_background_ratio "$DIRTY_BACKGROUND_RATIO")" \
		"$(vm_value compaction_proactiveness "$COMPACTION_PROACTIVENESS")" \
		"$WALT_OPT" "$(json_esc "$WALT_MODE")" "$wjson" "$(json_esc "$UFS_MODE")" "$ujson" "$DEEP_SLEEP_SYNC" "$sjson" "$ART_ISA_OPT" "$cur_pt" "$(warning_json)"
}

cmd_tuning_set() {
	walt_lock || fail "调优锁繁忙，请稍后重试"
	trap 'walt_unlock' EXIT
	[ "$#" -gt 0 ] || fail "缺少调优参数"
	load_tuning_conf
	local arg k v explicit_mode="" legacy_opt="" walt_touched=0 explicit_ufs="" ufs_touched=0
	for arg in "$@"; do
		k="${arg%%=*}"
		v="${arg#*=}"
		if [ "$k" = "walt_mode" ]; then
			case "$v" in
				system|powersave|balanced|efficiency|performance)
					explicit_mode="$v"
					walt_touched=1
					;;
				*) fail "无效的调优模式" ;;
			esac
			continue
		fi
		if [ "$k" = "ufs_mode" ]; then
			case "$v" in
				system|readahead|default|powersave)
					explicit_ufs="$v"
					ufs_touched=1
					;;
				*) fail "无效的调优模式" ;;
			esac
			continue
		fi
		case "$v" in ''|*[!0-9]*|0?*|????*) fail "无效的调优数值" ;; esac
		case "$k" in
			kswapd_swappiness) [ "$v" -le 200 ] && KSWAPD_SWAPPINESS="$v" ;;
			direct_swappiness) [ "$v" -le 200 ] && DIRECT_SWAPPINESS="$v" ;;
			max_comp_pct) [ "$v" -ge 10 ] && [ "$v" -le 90 ] && MAX_COMP_PCT="$v" ;;
			recomp) [ "$v" -le 1 ] && RECOMP="$v" ;;
			dedup) [ "$v" -le 1 ] && DEDUP="$v" ;;
			watermark_scale_factor) [ "$v" -ge 10 ] && [ "$v" -le 500 ] && WATERMARK_SCALE_FACTOR="$v" ;;
			vfs_cache_pressure) [ "$v" -ge 10 ] && [ "$v" -le 200 ] && VFS_CACHE_PRESSURE="$v" ;;
			dirty_ratio) [ "$v" -ge 5 ] && [ "$v" -le 60 ] && DIRTY_RATIO="$v" ;;
			dirty_background_ratio) [ "$v" -ge 1 ] && [ "$v" -le 30 ] && DIRTY_BACKGROUND_RATIO="$v" ;;
			compaction_proactiveness) [ "$v" -le 100 ] && COMPACTION_PROACTIVENESS="$v" ;;
			deep_sleep_sync) [ "$v" -le 1 ] && DEEP_SLEEP_SYNC="$v" ;;
			art_isa_opt) [ "$v" -le 1 ] && ART_ISA_OPT="$v" ;;
			walt_opt) [ "$v" -le 1 ] && { legacy_opt="$v"; walt_touched=1; } ;;
			ptshare_auto) [ "$v" -le 1 ] && PTSHARE_AUTO="$v" ;;
			*) fail "未知调优参数" ;;
		esac || fail "调优参数超出范围"
		case "$k" in deep_sleep_sync|art_isa_opt) warn "$k 为启动选项，需重启后核实" ;; esac
	done
	if [ -n "$explicit_mode" ]; then
		WALT_MODE="$explicit_mode"
		if [ "$WALT_MODE" = "system" ]; then
			WALT_OPT=0
		else
			WALT_OPT=1
		fi
	elif [ -n "$legacy_opt" ]; then
		if [ "$legacy_opt" -eq 0 ]; then
			WALT_MODE="system"
			WALT_OPT=0
		else
			[ "$WALT_MODE" = "system" ] && WALT_MODE="balanced"
			WALT_OPT=1
		fi
	fi
	[ -n "$explicit_ufs" ] && UFS_MODE="$explicit_ufs"
	if ! save_tuning_conf; then
		walt_unlock
		fail "写入调优配置失败"
	fi
	if [ "$walt_touched" -eq 1 ] && ! apply_walt_locked; then
		walt_unlock
		fail "应用调度参数失败"
	fi
	if ! apply_vm_tuning; then
		walt_unlock
		fail "配置已保存，$VM_ERROR"
	fi
	walt_unlock
	trap - EXIT
	if [ "$ufs_touched" -eq 1 ] && ! apply_ufs; then
		fail "应用 UFS 参数失败"
	fi
	klog "tuning updated: ks=$KSWAPD_SWAPPINESS ds=$DIRECT_SWAPPINESS mp=$MAX_COMP_PCT wm=$WATERMARK_SCALE_FACTOR vfs=$VFS_CACHE_PRESSURE walt=$WALT_MODE ufs=$UFS_MODE"
	cmd_tuning_get
}

cmd_tuning_reset() {
	walt_lock || fail "调优锁繁忙，请稍后重试"
	load_tuning_defaults
	if ! save_tuning_conf; then
		walt_unlock
		fail "写入默认调优配置失败"
	fi
	if ! apply_walt_locked; then
		walt_unlock
		fail "应用默认调度参数失败"
	fi
	if ! apply_vm_tuning; then
		walt_unlock
		fail "默认配置已保存，$VM_ERROR"
	fi
	walt_unlock
	apply_ufs || fail "应用默认 UFS 参数失败"
	warn "启动选项需重启后核实"
	klog "tuning reset to defaults"
	cmd_tuning_get
}

# ---- SVOOC & PLC Bypass Control ----
load_svooc_defaults() {
	SVOOC_MAX_MA=0
	SVOOC_SHELL_EMUL_C=0
	CHG_UP_LIMIT=0
	PLC_BYPASS=0
	VOOC_DISABLE=0
}

load_svooc_conf() {
	load_svooc_defaults
	read_settings "$SVOOC_CONF" SVOOC_MAX_MA SVOOC_SHELL_EMUL_C CHG_UP_LIMIT PLC_BYPASS VOOC_DISABLE
}

save_svooc_conf() {
	local tmp="$SVOOC_CONF.tmp.$$"
	rm -f "$tmp" 2>/dev/null
	if ! cat > "$tmp" 2>/dev/null <<EOF
SVOOC_MAX_MA=$SVOOC_MAX_MA
SVOOC_SHELL_EMUL_C=$SVOOC_SHELL_EMUL_C
CHG_UP_LIMIT=$CHG_UP_LIMIT
PLC_BYPASS=$PLC_BYPASS
VOOC_DISABLE=$VOOC_DISABLE
EOF
	then
		rm -f "$tmp" 2>/dev/null
		return 1
	fi
	chmod 0644 "$tmp" 2>/dev/null || true
	if ! mv -f "$tmp" "$SVOOC_CONF" 2>/dev/null; then
		rm -f "$tmp" 2>/dev/null
		return 1
	fi
	return 0
}

# Serialize the daemon and WebUI. Ownership records are valid for one kernel boot.
CHG_COMMON=/sys/class/oplus_chg/common
CHG_LIMIT="$CHG_COMMON/chg_up_limit"
CHG_PLC="$CHG_COMMON/plc"
BCC_NODE=/sys/class/oplus_chg/battery/bcc_current
CHG_STATE="$DATA_DIR/.charge_state"

charge_init() {
	local bid
	bid="$(sys_boot_id)"
	case "$bid" in ''|unknown) return 1 ;; esac
	if [ "$(rd "$CHG_STATE/boot")" != "$bid" ]; then
		rm -rf "$CHG_STATE" && mkdir -p "$CHG_STATE" && save_marker "$CHG_STATE/boot" "$bid" || return 1
	fi
}

charge_ready() {
	local t
	[ "$(rd /sys/class/power_supply/usb/online)" = 1 ] || return 1
	t="$(psy_batt_temp_deci)" || t=480
	if [ "$t" -ge 480 ] || [ "$t" -lt 0 ]; then
		touch "$CHG_STATE/hot" || klog "charge: 无法记录高温保护"
		return 1
	fi
	[ "$t" -gt 450 ] || rm -f "$CHG_STATE/hot"
	[ ! -e "$CHG_STATE/hot" ]
}

valid_limit() {
	printf '%s\n' "$1" | awk -F, '
		NR != 1 || NF != 5 || $1 !~ /^[01]$/ || $3 !~ /^[01]$/ {exit 1}
		{for (i=2; i<=4; i+=2) if ($i !~ /^(0|[1-9][0-9]?[0-9]?)$/ || $i>100) exit 1}
		$5 !~ /^-?(0|[1-9][0-9]*)$/ || $5 < -2147483648 || $5 > 2147483647 {exit 1}
	'
}

charge_limit() {
	local want="$1" file="$CHG_STATE/limit" orig last live target cap
	if [ "$want" = 0 ] && [ ! -f "$file" ]; then
		[ ! -f "$file.external" ] || rm -f "$file.external"
		return $?
	fi
	live="$(cat "$CHG_LIMIT" 2>/dev/null)" || return 1
	# R6 initializes both the cached payload and the backing structure to zero.
	[ -n "$live" ] || live=0,0,0,0,0
	valid_limit "$live" || return 1
	if [ -f "$file" ]; then
		read -r orig last < "$file" && valid_limit "$orig" && valid_limit "$last" || return 1
		if [ "$live" != "$last" ]; then
			touch "$file.external" && rm -f "$file" || return 1
			warn "停充策略已被系统接管"
			return 0
		fi
		if [ "$want" = 0 ]; then
			write_exact "$CHG_LIMIT" "$orig" && rm -f "$file" "$file.external"
			return $?
		fi
	else
		orig="$live"
	fi
	if [ -e "$file.external" ]; then
		warn "已保留系统更新的停充策略"
		return 0
	fi
	case "$orig" in
		1,*)
			cap="${orig#*,}"; cap="${cap%%,*}"
			if [ "$cap" -le "$want" ]; then
				[ ! -e "$file" ] || { write_exact "$CHG_LIMIT" "$orig" && rm -f "$file" || return 1; }
				warn "已保留系统更严格或相同的停充上限"
				return 0
			fi ;;
	esac
	# enable,value,force,recharge,callname. Do not force discharge.
	target="1,$want,0,$((want - 5)),7311"
	if [ "$live" != "$target" ]; then
		save_marker "$file" "$orig $target" || return 1
		if ! write_exact "$CHG_LIMIT" "$target"; then
			# A rejected update may leave our previous cap in force.
			if [ -n "$last" ] && [ "$(rd "$CHG_LIMIT")" = "$last" ]; then
				save_marker "$file" "$orig $last" || klog "charge: 无法保留原停充记录"
			fi
			return 1
		fi
	fi
	warn "停充参数已读回，实际停充由系统判定"
}

charge_plc() {
	local want="$1" file="$CHG_STATE/plc" live
	[ "$want" = 1 ] || [ -f "$file" ] || return 0
	live="$(rd "$CHG_PLC")"
	if [ "$want" = 0 ]; then
		if [ "$(rd "$file")" != stopping ]; then
			wr "$CHG_PLC" 'switch=0|callname=bushi_addon' && save_marker "$file" stopping || return 1
		fi
		# R6 queues a delayed disable (PLC_DISABLE_WAIT_DELAY).
		sleep 1.2
		case "$(rd "$CHG_PLC")" in
			status=[0125]) rm -f "$file" ;;
			*) warn "PLC 关闭尚未确认，等待驱动更新"; return 0 ;;
		esac
		return $?
	fi
	if [ "$(rd "$file")" = stopping ]; then
		case "$live" in
			status=[0125]) rm -f "$file" || return 1 ;;
			*) warn "PLC 正在关闭，请等待驱动确认"; return 0 ;;
		esac
	fi
	# Re-sending switch=1 would reset the driver's timeout and defeat protection.
	case "$live" in
		status=3) return 0 ;;
		status=2) [ ! -f "$file" ] || { warn "PLC 已退出，等待重新连接"; return 0; } ;;
		status=1|status=4|status=5) warn "PLC 当前受系统限制或正在切换"; return 0 ;;
		*) return 1 ;;
	esac
	touch "$file" || return 1
	if ! wr "$CHG_PLC" 'switch=1|callname=bushi_addon'; then
		charge_plc 0
		return 1
	fi
	[ "$(rd "$CHG_PLC")" = status=3 ] || warn "PLC 开启尚未确认"
}

# Only use debug switches for the explicit protocol disable and gauge interval.
# Never force VOOC_CURR: that bypasses the driver's minimum-vote arbitration.
charge_force() {
	local name="$1" want="$2" dir="/proc/oplus-votable/$1" file="$CHG_STATE/$1"
	local active value orig last
	[ "$want" != 0 ] || [ -f "$file" ] || return 0
	active="$(rd "$dir/force_active")"; value="$(rd "$dir/force_val")"
	case "$active" in 0|1) ;; *) return 1 ;; esac
	is_uint "$value" || return 1
	if [ -f "$file" ]; then
		read -r orig last < "$file" && is_uint "$orig" && is_uint "$last" || return 1
		if [ "$value" != "$last" ]; then
			rm -f "$file" || return 1
			[ "$want" = 0 ]; return $?
		fi
		if [ "$want" = 0 ]; then
			[ "$active" = 0 ] || write_exact "$dir/force_active" 0 || return 1
			write_exact "$dir/force_val" "$orig" && rm -f "$file"
			return $?
		fi
		[ "$active" = 1 ] && [ "$value" = "$want" ] && return 0
	else
		[ "$active" = 0 ] || { [ "$value" = "$want" ]; return $?; }
		orig="$value"
	fi
	save_marker "$file" "$orig $want" && write_exact "$dir/force_val" "$want" &&
		write_exact "$dir/force_active" 1 || { charge_force "$name" 0; return 1; }
}

# bcc_current_show does not reflect writes on R6. Check the actual BCC vote.
bcc_read() {
	awk '
		$2 == "BCC_VOTER:" {
			if ($3 == "en=1") {sub(/^v=/,"",$4); bcc=$4}
			else if ($3 != "en=0") bad=1
		}
		$2 ~ /^effective=/ && $3 == "type=Min" && $4 ~ /^v=-?[0-9]+$/ {
			sub(/^v=/,"",$4); effective=$4; found=1
		}
		END {if (bad || !found || (bcc != "" && bcc !~ /^[1-9][0-9]*$/)) exit 1
		     printf "%d %d\n", bcc, effective}
	' /proc/oplus-votable/VOOC_CURR/status 2>/dev/null
}

bcc_write() {
	local pair
	# PJZ110 has two cells. R6 expects 100 mA units at this interface.
	wr "$BCC_NODE" "$(($1 / 100))" && pair="$(bcc_read)" && [ "${pair% *}" = "$1" ] || return 1
	[ "$1" = 0 ] || { [ "${pair#* }" -gt 0 ] && [ "${pair#* }" -le "$1" ]; }
}

charge_current() {
	local want="$1" file="$CHG_STATE/bcc" pair live orig last
	if [ "$want" = 0 ] && [ ! -f "$file" ]; then
		[ ! -f "$file.external" ] || rm -f "$file.external"
		return $?
	fi
	pair="$(bcc_read)" || return 1
	live="${pair% *}"
	if [ -f "$file" ]; then
		read -r orig last < "$file" && is_uint "$orig" && is_uint "$last" || return 1
		if [ "$live" != "$last" ]; then
			touch "$file.external" && rm -f "$file" || return 1
			warn "系统已更新 BCC 投票，不再覆盖"
			return 0
		fi
	else
		orig="$live"
	fi
	if [ "$want" = 0 ]; then
		# This shared node also votes on active PPS/UFCS/wireless sessions.
		# Avoid touching another protocol after a live renegotiation.
		if [ "$(rd /sys/class/power_supply/usb/online)" = 1 ]; then
			case "$(rd "$CHG_COMMON/protocol_type")" in
				0|1|2|3|4) ;;
				*) warn "协议已切换，等待断开后释放 SVOOC 投票"; return 0 ;;
			esac
		fi
		bcc_write "$orig" && rm -f "$file" "$file.external"
		return $?
	fi
	if [ -f "$file.external" ]; then
		warn "已保留系统更新的 BCC 投票"; return 0
	fi
	[ "$(rd /proc/oplus-votable/VOOC_CURR/force_active)" = 0 ] || return 1
	[ "$((want % 100))" = 0 ] || warn "SVOOC 电流按 100 mA 向下取整"
	want=$((want / 100 * 100))
	if [ "$orig" -gt 0 ] && [ "$orig" -le "$want" ]; then
		[ ! -f "$file" ] || { bcc_write "$orig" && rm -f "$file" || return 1; }
		warn "已保留更低或相同的系统 BCC 上限"
		return 0
	fi
	[ "$((orig % 100))" = 0 ] || return 1
	if [ "$live" = "$want" ]; then
		[ "${pair#* }" -gt 0 ] && [ "${pair#* }" -le "$want" ]
		return $?
	fi
	save_marker "$file" "$orig $want" || return 1
	if ! bcc_write "$want"; then
		pair="$(bcc_read)" || return 1
		if [ -n "$last" ] && [ "${pair% *}" = "$last" ]; then
			save_marker "$file" "$orig $last" || klog "charge: 无法保留原 BCC 记录"
		else
			charge_current 0 || klog "charge: BCC 恢复未完成"
		fi
		return 1
	fi
}

# emul_temp is normally write-only. Track individual zones and verify via temp
# where possible. Never clear an unowned shell injection from cvchg.
zone_write() {
	local tz="$2" want="$3" file="$CHG_STATE/$1.${2##*/}" cur last
	if [ "$want" = 0 ]; then
		[ -f "$file" ] || return 0
		last="$(rd "$file")"
		cur="$(rd "$tz/emul_temp")"
		if is_uint "$cur" && [ "$cur" != "$last" ]; then
			rm -f "$file"; return $?
		fi
		wr "$tz/emul_temp" 0 || return 1
		cur="$(rd "$tz/emul_temp")"
		[ -z "$cur" ] || [ "$cur" = 0 ] || return 1
		[ -n "$cur" ] || warn "${tz##*/} 已提交释放，节点只写"
		rm -f "$file"; return $?
	fi
	[ -e "$tz/emul_temp" ] || return 1
	if [ -f "$file" ] && [ "$(rd "$file")" = "$want" ] && [ "$(rd "$tz/temp")" = "$want" ]; then
		return 0
	fi
	cur="$(rd "$tz/emul_temp")"
	if is_uint "$cur" && [ "$cur" != 0 ] && [ "$cur" != "$(rd "$file")" ]; then
		return 1
	fi
	save_marker "$file" "$want" && wr "$tz/emul_temp" "$want" || return 1
	cur="$(rd "$tz/emul_temp")"
	if [ -n "$cur" ]; then
		[ "$cur" = "$want" ] || return 1
	elif [ "$(rd "$tz/temp")" != "$want" ]; then
		warn "${tz##*/} 仿真温度无法直接确认"
	fi
}

release_zones() {
	local file name rc=0
	for file in "$CHG_STATE/$1".thermal_zone*; do
		[ -f "$file" ] || continue
		name="${file##*.}"
		is_uint "${name#thermal_zone}" || return 1
		zone_write "$1" "/sys/class/thermal/$name" 0 || rc=1
	done
	return "$rc"
}

charge_shell() {
	local path
	if [ "$1" = 0 ]; then
		release_zones svooc
		return $?
	fi
	path="$(find_shell_back_emul)" || return 1
	path="${path%/*}"
	if [ -e "$CHG_STATE/thermal.${path##*/}" ]; then
		return 1
	fi
	zone_write svooc "$path" "$(($1 * 100))"
}

release_svooc_overrides() {
	local rc=0
	charge_shell 0 || rc=1
	charge_current 0 || rc=1
	charge_force VOOC_DISABLE 0 || rc=1
	charge_plc 0 || rc=1
	charge_limit 0 || rc=1
	return "$rc"
}

svooc_valid() {
	case "$PLC_BYPASS:$VOOC_DISABLE" in [01]:[01]) ;; *) return 1 ;; esac
	[ "$SVOOC_MAX_MA" = 0 ] || { [ "$SVOOC_MAX_MA" -ge 1000 ] && [ "$SVOOC_MAX_MA" -le 11000 ]; } || return 1
	[ "$SVOOC_SHELL_EMUL_C" = 0 ] || { [ "$SVOOC_SHELL_EMUL_C" -ge 350 ] && [ "$SVOOC_SHELL_EMUL_C" -le 440 ]; } || return 1
	[ "$CHG_UP_LIMIT" = 0 ] || { [ "$CHG_UP_LIMIT" -ge 60 ] && [ "$CHG_UP_LIMIT" -le 100 ]; }
}

apply_svooc_once() {
	local limit="$CHG_UP_LIMIT" current=0 shell_c=0 errors=""
	[ "$limit" != 100 ] || limit=0
	if ! svooc_valid; then
		release_svooc_overrides
		return 1
	fi
	if [ "$SVOOC_MAX_MA $SVOOC_SHELL_EMUL_C $limit $PLC_BYPASS $VOOC_DISABLE" = "0 0 0 0 0" ]; then
		release_svooc_overrides
		return $?
	fi
	if ! charge_ready; then
		warn "未连接、温度异常或处于保护期，等待安全充电条件"
		release_svooc_overrides
		return $?
	fi
	if [ "$VOOC_DISABLE" = 0 ] && [ "$(rd "$CHG_COMMON/protocol_type")" = 2 ]; then
		current="$SVOOC_MAX_MA"
		shell_c="$SVOOC_SHELL_EMUL_C"
	elif [ "$SVOOC_MAX_MA:$SVOOC_SHELL_EMUL_C" != 0:0 ]; then
		warn "等待有线 SVOOC 协议，当前未应用电流和壳温"
	fi
	charge_shell "$shell_c" || errors="$errors shell_back"
	charge_current "$current" || errors="$errors BCC"
	charge_force VOOC_DISABLE "$VOOC_DISABLE" || errors="$errors VOOC_DISABLE"
	charge_limit "$limit" || errors="$errors chg_up_limit"
	charge_plc "$PLC_BYPASS" || errors="$errors PLC"
	if [ -n "$errors" ]; then
		CHARGE_ERROR="节点写入或读回失败$errors"
		return 1
	fi
	return 0
}

cmd_svooc_get() {
	local plc limit
	load_svooc_conf
	plc="$(rd "$CHG_PLC")"
	limit="$(rd "$CHG_LIMIT")"
	if [ -z "$API_WARNING" ]; then
		if [ "$PLC_BYPASS" = 1 ] && [ "$plc" != status=3 ]; then
			warn "PLC 尚未确认开启"
		fi
		case "$CHG_UP_LIMIT" in
			0|100) ;;
			*) case "$limit" in
				"1,$CHG_UP_LIMIT,"*) warn "停充参数已读回，实际停充由系统判定" ;;
				*) warn "设定的停充上限尚未确认" ;;
			esac ;;
		esac
		if [ "$SVOOC_MAX_MA:$SVOOC_SHELL_EMUL_C" != 0:0 ] && [ "$(rd "$CHG_COMMON/protocol_type")" != 2 ]; then
			warn "等待有线 SVOOC 协议"
		fi
	fi
	printf '{"ok":true,"svooc_max_ma":%d,"svooc_shell_emul_c":%d,"chg_up_limit":%d,"plc_bypass":%d,"vooc_disable":%d,"plc_live":"%s","limit_live":"%s"%s}\n' \
		"$SVOOC_MAX_MA" "$SVOOC_SHELL_EMUL_C" "$CHG_UP_LIMIT" "$PLC_BYPASS" "$VOOC_DISABLE" "$(json_esc "$plc")" "$(json_esc "$limit")" "$(warning_json)"
}

cmd_svooc_set() {
	local arg k v
	charge_init || fail "充电策略记录不可用"
	load_svooc_conf
	[ "$#" -gt 0 ] || fail "缺少充电参数"
	for arg in "$@"; do
		k="${arg%%=*}"; v="${arg#*=}"
		case "$v" in ''|*[!0-9]*|0?*|??????*) fail "充电参数无效" ;; esac
		case "$k" in
			svooc_max_ma) SVOOC_MAX_MA="$v" ;;
			svooc_shell_emul_c) SVOOC_SHELL_EMUL_C="$v" ;;
			chg_up_limit) CHG_UP_LIMIT="$v" ;;
			plc_bypass) PLC_BYPASS="$v" ;;
			vooc_disable) VOOC_DISABLE="$v" ;;
			*) fail "未知充电参数" ;;
		esac
	done
	svooc_valid || fail "充电参数超出范围"
	if [ "$SVOOC_MAX_MA $SVOOC_SHELL_EMUL_C $CHG_UP_LIMIT $PLC_BYPASS $VOOC_DISABLE" != "0 0 0 0 0" ]; then
		daemon_running >/dev/null || fail "充电保护进程未运行"
	fi
	if ! apply_svooc_once || ! save_svooc_conf; then
		load_svooc_conf
		apply_svooc_once || klog "svooc: 恢复之前策略未完成"
		fail "${CHARGE_ERROR:-充电设置写入或恢复失败}"
	fi
	klog "svooc: 已保存 max_ma=$SVOOC_MAX_MA shell=$SVOOC_SHELL_EMUL_C limit=$CHG_UP_LIMIT plc=$PLC_BYPASS vooc_dis=$VOOC_DISABLE $API_WARNING"
	cmd_svooc_get
}

cmd_svooc_reset() {
	charge_init || fail "充电策略记录不可用"
	load_svooc_defaults
	if ! save_svooc_conf; then
		release_svooc_overrides || klog "svooc: 恢复失败"
		fail "写入 SVOOC 默认配置失败"
	fi
	release_svooc_overrides || fail "恢复充电策略失败"
	cmd_svooc_get
}

record_charge_sample() {
	local sess_file="$1"
	local now soc vbat_uv batt_temp proto vbat_mv ibat_ma cell_mult abs_ma p_w10
	now="$(date +%s 2>/dev/null || echo 0)"
	soc="$(rd /sys/class/power_supply/battery/capacity)"
	vbat_uv="$(rd /sys/class/power_supply/battery/voltage_now)"
	proto="$(rd /sys/class/oplus_chg/common/protocol_type)"
	is_uint "$now" || now=0
	is_uint "$soc" || soc=0
	is_uint "$vbat_uv" || vbat_uv=0
	is_uint "$proto" || proto=0

	batt_temp=""
	if ! batt_temp="$(psy_batt_temp_deci)"; then
		tz_load_paths
		if [ -n "$TZ_BATT" ]; then
			batt_temp="$(tz_read_deci "$TZ_BATT" -20000 100000 0)" || batt_temp=""
		fi
	fi
	is_signed_int "$batt_temp" || batt_temp=-9999

	vbat_mv="$vbat_uv"
	[ "$vbat_mv" -gt 20000 ] && vbat_mv=$((vbat_mv / 1000))
	ibat_ma="$(psy_batt_current_ma)"
	cell_mult=2
	[ "$vbat_mv" -gt 6000 ] && cell_mult=1
	# On OP13, negative current_now = net charging into battery; positive = net discharging.
	# Only count actual net charging power into the charge curve (discharging clamps to 0.0W).
	if [ "$ibat_ma" -lt 0 ]; then
		abs_ma=$(( -ibat_ma ))
		p_w10=$(( (vbat_mv * abs_ma * cell_mult) / 100000 ))
	else
		p_w10=0
	fi
	printf '%s,%s,%s,%s,%s,%s,%s\n' "$now" "$soc" "$p_w10" "$vbat_mv" "$ibat_ma" "$batt_temp" "$proto" >> "$sess_file" 2>/dev/null
}

prune_old_sessions() {
	local cnt=0 f
	for f in $(ls -1t "$SESS_DIR"/*.csv 2>/dev/null); do
		cnt=$((cnt + 1))
		[ "$cnt" -gt 30 ] && rm -f "$f" 2>/dev/null
	done
}

charge_refresh() {
	local rc=0
	charge_init || return 1
	load_thermal_conf
	apply_thermal || rc=1
	load_svooc_conf
	apply_svooc_once || rc=1
	return "$rc"
}

charge_cleanup() {
	local rc=0
	charge_init || return 1
	release_thermal || rc=1
	release_svooc_overrides || rc=1
	rm -f "$DATA_DIR/.active_session" || rc=1
	[ "$(rd "$SVOOC_PIDFILE")" != "$$" ] || rm -f "$SVOOC_PIDFILE" || rc=1
	return "$rc"
}

svooc_daemon_cleanup() {
	[ "$SVOOC_DAEMON_CLEANED" = 0 ] || return 0
	SVOOC_DAEMON_CLEANED=1
	control_lock charge charge_cleanup || klog "daemon: 充电或温控恢复未完成"
}

daemon_claim() {
	daemon_running >/dev/null && return 2
	save_marker "$SVOOC_PIDFILE" "$$"
}

cmd_svooc_daemon() {
	local rc=0 failed=0
	mkdir -p "$SESS_DIR" "$LOG_DIR" || return 1
	control_lock charge daemon_claim || rc=$?
	[ "$rc" != 2 ] || return 0
	[ "$rc" = 0 ] || return 1
	SVOOC_DAEMON_CLEANED=0
	trap 'svooc_daemon_cleanup; exit 0' TERM INT HUP
	trap 'svooc_daemon_cleanup' EXIT
	klog "daemon started (pid=$$)"
	local cur_sess="" last_rec=0 now online
	while enabled "$MODDIR"; do
		online="$(rd /sys/class/power_supply/usb/online)"
		if control_lock charge charge_refresh; then
			failed=0
		else
			[ "$failed" = 1 ] || klog "daemon: 充电或温控应用/恢复失败，参见节点状态"
			failed=1
		fi
		if [ -e "$GPU_BOOT_FILE" ]; then
			control_lock gpu gpu_boot_watch || klog "daemon: GPU 开机应用未确认"
		fi
		# WALT is applied at boot (+25s settle) and on explicit user changes only;
		# never poll/overwrite ColorOS urcc scene transitions in the background loop.
		now="$(date +%s 2>/dev/null || echo 0)"
		is_uint "$now" || now=0
		if [ "$online" = 1 ]; then
			if [ -z "$cur_sess" ]; then
				cur_sess="$SESS_DIR/$(date '+%Y%m%d_%H%M%S' 2>/dev/null).csv"
				printf '%s' "$(basename "$cur_sess" .csv)" > "$DATA_DIR/.active_session" 2>/dev/null
				record_charge_sample "$cur_sess"
				last_rec="$now"
				prune_old_sessions
				klog "charge session started: $(basename "$cur_sess")"
			elif [ $((now - last_rec)) -ge 15 ]; then
				record_charge_sample "$cur_sess"
				last_rec="$now"
			fi
		else
			if [ -n "$cur_sess" ]; then
				klog "charge session ended: $(basename "$cur_sess")"
				cur_sess=""
				rm -f "$DATA_DIR/.active_session" 2>/dev/null
			fi
		fi
		if [ "$online" = 1 ] || [ "$failed" = 1 ]; then sleep 5; else sleep 30; fi
	done
	# Disable/remove can be marked while the phone is still charging.
	svooc_daemon_cleanup
}

# ---- Overview JSON ----
cmd_overview() {
	local detail_mode=1
	case "$1" in
		quick|light) detail_mode=0 ;;
	esac
	local kver uptime_s disp_ok=0 sample_ts
	kver="$(uname -r 2>/dev/null)"
	uptime_s="$(awk '{print int($1)}' /proc/uptime 2>/dev/null)"
	sample_ts="$(date +%s 2>/dev/null || echo 0)"
	is_uint "$sample_ts" || sample_ts=0
	[ -d /sys/kernel/oplus_display ] && disp_ok=1

	local ko_match=0 script_active=0
	release_matches && ko_match=1
	supported && enabled "$MODDIR" && script_active=1
	# memcomp stats & boot compressor state
	memcomp_collect_status
	local mc_ok="$MC_OK" mc_algo="$MC_ALGO" mc_orig=0 mc_comp=0
	if [ "$mc_ok" -eq 1 ] && [ -r /sys/kernel/mm/memcomp/stat ]; then
		read -r mc_orig mc_comp _ < /sys/kernel/mm/memcomp/stat 2>/dev/null
	fi
	case "$mc_orig" in ''|*[!0-9]*) mc_orig=0 ;; esac
	case "$mc_comp" in ''|*[!0-9]*) mc_comp=0 ;; esac

	# battery & charging telemetry
	local soc vbat_uv batt_temp="" batt_temp_src="none" usb_online proto plc_st chg_status
	soc="$(rd /sys/class/power_supply/battery/capacity)"
	vbat_uv="$(rd /sys/class/power_supply/battery/voltage_now)"
	usb_online="$(rd /sys/class/power_supply/usb/online)"
	proto="$(rd /sys/class/oplus_chg/common/protocol_type)"
	plc_st="$(rd /sys/class/oplus_chg/common/plc)"
	chg_status="$(rd /sys/class/power_supply/battery/status)"
	is_uint "$soc" || soc=0
	is_uint "$vbat_uv" || vbat_uv=0
	is_uint "$usb_online" || usb_online=0
	is_uint "$proto" || proto=0
	# Preserve missing PLC telemetry as unconfirmed.

	local vbat_mv="$vbat_uv"
	[ "$vbat_mv" -gt 20000 ] && vbat_mv=$((vbat_mv / 1000))
	local vbat_max_uv vbat_min_uv vbat1_mv vbat2_mv vdiff_mv
	vbat_max_uv="$(rd /sys/class/power_supply/battery/voltage_max)"
	vbat_min_uv="$(rd /sys/class/power_supply/battery/voltage_min)"
	is_uint "$vbat_max_uv" || vbat_max_uv="$vbat_uv"
	is_uint "$vbat_min_uv" || vbat_min_uv="$vbat_uv"
	vbat1_mv="$vbat_max_uv"
	vbat2_mv="$vbat_min_uv"
	[ "$vbat1_mv" -gt 20000 ] && vbat1_mv=$((vbat1_mv / 1000))
	[ "$vbat2_mv" -gt 20000 ] && vbat2_mv=$((vbat2_mv / 1000))
	vdiff_mv=$((vbat1_mv - vbat2_mv))
	[ "$vdiff_mv" -lt 0 ] && vdiff_mv=$(( -vdiff_mv ))

	local vbus_uv vbus_mv
	vbus_uv="$(rd /sys/class/power_supply/usb/voltage_now)"
	is_uint "$vbus_uv" || vbus_uv=0
	vbus_mv="$vbus_uv"
	[ "$vbus_mv" -gt 20000 ] && vbus_mv=$((vbus_mv / 1000))

	local ibat_ma
	ibat_ma="$(psy_batt_current_ma)"
	# OnePlus 13 is 2S dual-cell; voltage_now is usually single-cell (~4200mV) or pack (~8400mV)
	local cell_mult=2
	[ "$vbat_mv" -gt 6000 ] && cell_mult=1
	local abs_ma="$ibat_ma"
	[ "$abs_ma" -lt 0 ] && abs_ma=$(( -abs_ma ))
	local power_mw=$(( (vbat_mv * abs_ma * cell_mult) / 1000 ))

	# Deep battery health & temperature telemetry (QMAX / FCC / RM / SOH / CC / BTB / hotspot)
	local batt_fcc=0 batt_rm=0 batt_soh=0 batt_cc=0 batt_type="" batt_manu="" chip_soc="" design_cap=0 batt_qmax=0 bs_soc_centi=""
	batt_rm="$(rd /sys/class/oplus_chg/battery/battery_rm)"
	chip_soc="$(rd /sys/class/oplus_chg/battery/chip_soc)"
	if [ "$detail_mode" -eq 1 ]; then
		batt_fcc="$(rd /sys/class/oplus_chg/battery/battery_fcc)"
		batt_soh="$(rd /sys/class/oplus_chg/battery/battery_soh)"
		batt_cc="$(rd /sys/class/oplus_chg/battery/battery_cc)"
		[ -z "$batt_cc" ] && batt_cc="$(rd /sys/class/power_supply/battery/cycle_count)"
		batt_type="$(rd /sys/class/oplus_chg/battery/battery_type)"
		batt_manu="$(rd /sys/class/oplus_chg/battery/battery_manu_date)"
		design_cap="$(rd /sys/class/oplus_chg/battery/design_capacity)"
		if [ -r /sys/class/oplus_chg/battery/battery_log_head ] && [ -r /sys/class/oplus_chg/battery/battery_log_content ]; then
			local log_parsed
			log_parsed="$(awk -F',' '
				NR==1 { for(i=1;i<=NF;i++) idx[$i]=i; next }
				NF>5 {
					q = (idx["batt_qmax"] ? $(idx["batt_qmax"]) : "")
					s = (idx["bs_soc_centi"] ? $(idx["bs_soc_centi"]) : "")
					printf "%s %s", (q ? q : "0"), (s ? s : "")
					exit
				}
			' /sys/class/oplus_chg/battery/battery_log_head /sys/class/oplus_chg/battery/battery_log_content 2>/dev/null)"
			read -r batt_qmax bs_soc_centi <<EOF
$log_parsed
EOF
		fi
		is_uint "$batt_qmax" || batt_qmax=0
		# Fallback: oplus_monitor caches QMAX=0 after boot until first charger/BCC read;
		# reading bcc_parms queries ADSP directly (fields 4 & 5 = qmax_1 + qmax_2).
		if [ "$batt_qmax" -le 0 ] && [ -r /sys/class/oplus_chg/battery/bcc_parms ]; then
			local bcc_q
			bcc_q="$(awk -F',' 'NF>=5 { q = int($4) + int($5); if (q > 500 && q < 20000) print q }' /sys/class/oplus_chg/battery/bcc_parms 2>/dev/null)"
			case "$bcc_q" in ''|*[!0-9]*) ;; *) [ "$bcc_q" -gt 0 ] && batt_qmax="$bcc_q" ;; esac
		fi
	fi
	is_uint "$batt_fcc" || batt_fcc=0
	is_uint "$batt_rm" || batt_rm=0
	is_uint "$batt_soh" || batt_soh=0
	is_uint "$batt_cc" || batt_cc=0
	is_uint "$chip_soc" || chip_soc="$soc"
	is_uint "$design_cap" || design_cap=0
	is_uint "$batt_qmax" || batt_qmax=0

	# Live temperature telemetry via single awk pass (HAL fallback only on full/manual overview)
	collect_temps_batch
	batt_temp="$T_BATT"; batt_temp_src="$T_BATT_SRC"
	local shell_temp="$T_SHELL" shell_temp_src="$T_SHELL_SRC"
	if [ -z "$shell_temp" ]; then
		if [ "$detail_mode" -eq 1 ]; then
			if shell_temp="$(read_skin_hal_deci)"; then
				shell_temp_src="skin_hal"
			else
				shell_temp=""
				shell_temp_src="none"
			fi
		else
			shell_temp_src="skipped_hal"
		fi
	fi
	local btb_temp="$T_BTB" btb_temp_src="$T_BTB_SRC"
	local hotspot_temp="$T_HOT" hotspot_temp_src="$T_HOT_SRC"

	local shutdown_mv=0
	if [ "$detail_mode" -eq 1 ] && [ -r /proc/oplus-votable/GAUGE_SHUTDOWN_VOLTAGE/status ]; then
		shutdown_mv="$(awk -F'v=' '/effective=/{split($2,a,/[ \r\n]/); print a[1]; exit}' /proc/oplus-votable/GAUGE_SHUTDOWN_VOLTAGE/status 2>/dev/null)"
	fi
	case "$shutdown_mv" in ''|*[!0-9]*) shutdown_mv=0 ;; esac

	# PTShare telemetry
	local pt_ok=0 pt_auto=0 pt_vmas=0
	if [ -r /proc/sys/vm/ptshare_auto ]; then
		pt_ok=1
		pt_auto="$(rd /proc/sys/vm/ptshare_auto)"
		pt_vmas="$(rd /proc/sys/vm/ptshare_auto_vmas)"
		case "$pt_auto" in 0|1) ;; *) pt_auto=0 ;; esac
		case "$pt_vmas" in ''|*[!0-9]*) pt_vmas=0 ;; esac
	fi

	# Heavy scans (WALT 11+ nodes, UFS 24+ nodes, module conflicts, Deep Sleep) only on full overview
	local wjson="null" ujson="null" sjson="null" svcjson="null"
	if [ "$detail_mode" -eq 1 ]; then
		local cvchg_running=0 cvchg_ko=0 uvctl_ko=0 cv_conflict uv_conflict
		cv_conflict="$(conflict cvchg)"
		uv_conflict="$(conflict uvctl)"
		cv_service_running && cvchg_running=1
		[ -d /sys/module/cvchg ] && cvchg_ko=1
		[ -d /sys/module/uvctl ] && uvctl_ko=1
		svcjson="$(printf '{"cvchg_running":%d,"cvchg_ko":%d,"uvctl_ko":%d,"cvchg_conflict":"%s","uvctl_conflict":"%s"}' \
			"$cvchg_running" "$cvchg_ko" "$uvctl_ko" "$cv_conflict" "$uv_conflict")"
		walt_collect_status
		ufs_collect_status
		wjson="$(printf '{"configured":"%s","effective_state":"%s","available":%d,"matched":%d}' \
			"$(json_esc "$WALT_MODE")" "$(json_esc "$WALT_EFF_STATE")" "$WALT_AVAIL" "$WALT_MATCH")"
		ujson="$(printf '{"configured":"%s","effective_state":"%s","available":%d,"matched":%d}' \
			"$(json_esc "$UFS_MODE")" "$(json_esc "$UFS_EFF_STATE")" "$UFS_AVAIL" "$UFS_MATCH")"
		sjson="$(deep_sleep_status_json)"
	fi

	printf '{"ok":true,"detail_included":%d,"sample_ts":%s,"kver":"%s","uptime_s":%s,"display_ok":%d,"expected_release":"%s","ko_release_match":%d,"script_active":%d,"memcomp":{"ok":%d,"algo":"%s","orig_bytes":%s,"comp_bytes":%s,"boot_compressor":"%s","boot_compressor_supported":%d,"boot_state":"%s","next_compressor":"%s","reboot_pending":%d},"ptshare":{"ok":%d,"auto":%d,"vmas":%s},"walt":%s,"ufs":%s,"deep_sleep":%s,"battery":{"soc":%s,"chip_soc":%s,"real_soc_str":"%s","vbat_mv":%s,"vbat1_mv":%s,"vbat2_mv":%s,"vdiff_mv":%s,"vbus_mv":%s,"ibat_ma":%s,"power_mw":%s,"batt_temp_deci":%s,"batt_temp_src":"%s","shell_temp_deci":%s,"shell_temp_src":"%s","btb_temp_deci":%s,"btb_temp_src":"%s","hotspot_temp_deci":%s,"hotspot_temp_src":"%s","usb_online":%s,"proto":%s,"plc":"%s","status":"%s","qmax":%s,"fcc":%s,"rm":%s,"soh":%s,"cc":%s,"design_cap":%s,"shutdown_mv":%s,"type":"%s","manu_date":"%s"},"services":%s}\n' \
		"$detail_mode" "$sample_ts" "$(json_esc "$kver")" "${uptime_s:-0}" "$disp_ok" "$EXPECTED_RELEASE" "$ko_match" "$script_active" \
		"$mc_ok" "$(json_esc "$mc_algo")" "$mc_orig" "$mc_comp" "$(json_esc "$MC_BOOT_COMP")" "$MC_BOOT_SUPPORTED" "$(json_esc "$MC_BOOT_STATE")" "$(json_esc "$MC_NEXT_COMP")" "$MC_REBOOT_PENDING" \
		"$pt_ok" "$pt_auto" "$pt_vmas" \
		"$wjson" "$ujson" "$sjson" \
		"$soc" "$chip_soc" "$(json_esc "$bs_soc_centi")" "$vbat_mv" "$vbat1_mv" "$vbat2_mv" "$vdiff_mv" "$vbus_mv" "$ibat_ma" "$power_mw" \
		"$(json_int_or_null "$batt_temp")" "$(json_esc "$batt_temp_src")" \
		"$(json_int_or_null "$shell_temp")" "$(json_esc "$shell_temp_src")" \
		"$(json_int_or_null "$btb_temp")" "$(json_esc "$btb_temp_src")" \
		"$(json_int_or_null "$hotspot_temp")" "$(json_esc "$hotspot_temp_src")" \
		"$usb_online" "$proto" "$(json_esc "$plc_st")" "$(json_esc "$chg_status")" \
		"$batt_qmax" "$batt_fcc" "$batt_rm" "$batt_soh" "$batt_cc" "$design_cap" "$shutdown_mv" "$(json_esc "$batt_type")" "$(json_esc "$batt_manu")" \
		"$svcjson"
}

# ---- Thermal Relax (Safe Extreme-GT-style thermal easing, never masks usb-therm or batt-therm) ----
load_thermal_defaults() {
	THERMAL_ENABLE=0
	THERMAL_DISABLE_HORAE=1
	THERMAL_GAUGE_FAST=1
	THERMAL_SHELL_MC=33000
	THERMAL_BOARD_MC=29500
}

load_thermal_conf() {
	load_thermal_defaults
	read_settings "$THERMAL_CONF" THERMAL_ENABLE THERMAL_DISABLE_HORAE THERMAL_GAUGE_FAST THERMAL_SHELL_MC THERMAL_BOARD_MC
}

save_thermal_conf() {
	local tmp="$THERMAL_CONF.tmp.$$"
	rm -f "$tmp" 2>/dev/null
	if ! cat > "$tmp" 2>/dev/null <<EOF
THERMAL_ENABLE=$THERMAL_ENABLE
THERMAL_DISABLE_HORAE=$THERMAL_DISABLE_HORAE
THERMAL_GAUGE_FAST=$THERMAL_GAUGE_FAST
THERMAL_SHELL_MC=$THERMAL_SHELL_MC
THERMAL_BOARD_MC=$THERMAL_BOARD_MC
EOF
	then
		rm -f "$tmp" 2>/dev/null
		return 1
	fi
	chmod 0644 "$tmp" 2>/dev/null || true
	if ! mv -f "$tmp" "$THERMAL_CONF" 2>/dev/null; then
		rm -f "$tmp" 2>/dev/null
		return 1
	fi
	return 0
}

apply_thermal_zones() {
	local tz t want touched=0 rc=0
	# Only named zones with a matching release record. /proc/shell-temp
	# indexes have no verifiable mapping or ownership on this build.
	for tz in /sys/class/thermal/thermal_zone*; do
		[ -r "$tz/type" ] && [ -e "$tz/emul_temp" ] || continue
		t="$(rd "$tz/type")"
		case "$t" in
			pm8550_gpio03_usr|pm8550vs_g_tz|pm8550b_tz|pm8550vs_c_tz|pa-therm2-sys3|rear-tof-therm|cam-flash-therm|wlan-therm|xo-therm|oplus_thermal_ipa|board_temp|ap_ntc|ltepa_ntc|nrpa_ntc|wcn_temp)
				want="$THERMAL_BOARD_MC" ;;
			# The charge controllers share shell_back. Never mask battery or USB.
			shell_back|*usb*|*batt*) continue ;;
			shell*) want="$THERMAL_SHELL_MC" ;;
			*) continue ;;
		esac
		touched=1
		zone_write thermal "$tz" "$want" || rc=1
	done
	[ "$touched" = 1 ] && [ "$rc" = 0 ]
}

# Avoid a persistent disable across a crash. Only restart a service we stopped.
thermal_horae() {
	local file="$CHG_STATE/horae" state i=0 expect
	state="$(getprop init.svc.horae)"
	if [ "$1" = 1 ]; then
		case "$state" in
			stopped) return 0 ;;
			running) touch "$file" && stop horae 2>/dev/null || return 1 ;;
			'') warn "系统未提供 horae 服务，已跳过"; return 0 ;;
			*) return 1 ;;
		esac
		expect=stopped
	else
		[ -e "$file" ] || return 0
		[ "$state" = running ] || start horae 2>/dev/null || return 1
		expect=running
	fi
	while [ "$(getprop init.svc.horae)" != "$expect" ]; do
		i=$((i + 1))
		[ "$i" -lt 10 ] || return 1
		sleep 0.1
	done
	[ "$expect" = stopped ] || rm -f "$file"
}

thermal_valid() {
	case "$THERMAL_ENABLE:$THERMAL_DISABLE_HORAE:$THERMAL_GAUGE_FAST" in [01]:[01]:[01]) ;; *) return 1 ;; esac
	[ "$THERMAL_SHELL_MC" -ge 25000 ] && [ "$THERMAL_SHELL_MC" -le 42000 ] &&
		[ "$THERMAL_BOARD_MC" -ge 25000 ] && [ "$THERMAL_BOARD_MC" -le 42000 ]
}

apply_thermal() {
	local state="$CHG_STATE/thermal" gauge=0 settings
	if ! thermal_valid; then
		release_thermal
		return 1
	fi
	if [ "$THERMAL_ENABLE" = 0 ]; then
		release_thermal
		return $?
	fi
	if ! charge_ready; then
		warn "等待有线充电和安全温度，温控放宽未生效"
		release_thermal
		return $?
	fi
	settings="$THERMAL_DISABLE_HORAE $THERMAL_GAUGE_FAST $THERMAL_BOARD_MC $THERMAL_SHELL_MC"
	if [ "$(rd "$state")" = "$settings" ]; then
		warn "温控为本次连接的请求，仿真节点可能仅支持写入"
		return 0
	fi
	[ "$THERMAL_GAUGE_FAST" = 0 ] || gauge=1000
	if ! save_marker "$state" pending ||
	   ! apply_thermal_zones ||
	   ! thermal_horae "$THERMAL_DISABLE_HORAE" ||
	   ! charge_force GAUGE_UPDATE "$gauge" ||
	   ! save_marker "$state" "$settings"; then
		release_thermal || klog "thermal: 部分节点待恢复"
		return 1
	fi
	return 0
}

cmd_thermal_apply() {
	charge_init || return 1
	load_thermal_conf
	apply_thermal
}

release_thermal() {
	local err=0
	[ -f "$CHG_STATE/thermal" ] || return 0
	release_zones thermal || err=1
	thermal_horae 0 || err=1
	charge_force GAUGE_UPDATE 0 || err=1
	if [ "$err" = 0 ]; then
		rm -f "$CHG_STATE/thermal"
	else
		save_marker "$CHG_STATE/thermal" release_pending
		return 1
	fi
}

cmd_thermal_get() {
	load_thermal_conf
	if [ "$THERMAL_ENABLE" = 1 ] && [ -z "$API_WARNING" ]; then
		if ! daemon_running >/dev/null || [ "$(rd "$CHG_STATE/boot")" != "$(sys_boot_id)" ] ||
		   [ "$(rd "$CHG_STATE/thermal")" != "$THERMAL_DISABLE_HORAE $THERMAL_GAUGE_FAST $THERMAL_BOARD_MC $THERMAL_SHELL_MC" ]; then
			warn "温控配置已保存，当前应用未确认"
		fi
	fi
	printf '{"ok":true,"enabled":%d,"disable_horae":%d,"gauge_fast":%d,"shell_mc":%d,"board_mc":%d%s}\n' \
		"$THERMAL_ENABLE" "$THERMAL_DISABLE_HORAE" "$THERMAL_GAUGE_FAST" "$THERMAL_SHELL_MC" "$THERMAL_BOARD_MC" "$(warning_json)"
}

cmd_thermal_set() {
	local arg k v
	charge_init || fail "温控记录不可用"
	load_thermal_conf
	[ "$#" -gt 0 ] || fail "缺少温控参数"
	for arg in "$@"; do
		k="${arg%%=*}"; v="${arg#*=}"
		case "$v" in ''|*[!0-9]*|0?*|??????*) fail "温控参数无效" ;; esac
		case "$k" in
			enabled) THERMAL_ENABLE="$v" ;;
			disable_horae) THERMAL_DISABLE_HORAE="$v" ;;
			gauge_fast) THERMAL_GAUGE_FAST="$v" ;;
			shell_mc) THERMAL_SHELL_MC="$v" ;;
			board_mc) THERMAL_BOARD_MC="$v" ;;
			*) fail "未知温控参数" ;;
		esac
	done
	thermal_valid || fail "温控参数超出范围"
	[ "$THERMAL_ENABLE" = 0 ] || daemon_running >/dev/null || fail "温控保护进程未运行"
	if ! apply_thermal || ! save_thermal_conf; then
		load_thermal_conf
		apply_thermal || klog "thermal: 恢复之前策略未完成"
		fail "应用或保存温控设置失败"
	fi
	klog "thermal: 已保存 enable=$THERMAL_ENABLE $API_WARNING"
	cmd_thermal_get
}

cmd_thermal_reset() {
	charge_init || fail "温控记录不可用"
	load_thermal_defaults
	if ! save_thermal_conf; then
		release_thermal || klog "thermal: 恢复失败"
		fail "写入温控默认配置失败"
	fi
	release_thermal || fail "恢复原厂温控失败"
	cmd_thermal_get
}

# ---- Charge Session History & Logs API ----
cmd_chg_sessions() {
	mkdir -p "$SESS_DIR" 2>/dev/null
	local active_id=""
	[ -r "$DATA_DIR/.active_session" ] && active_id="$(cat "$DATA_DIR/.active_session" 2>/dev/null | tr -d '\r\n')"
	printf '{"ok":true,"active_id":"%s","sessions":[' "$(json_esc "$active_id")"
	local first=1 f id stats
	for f in $(ls -1t "$SESS_DIR"/*.csv 2>/dev/null); do
		[ -s "$f" ] || continue
		id="$(basename "$f" .csv)"
		case "$id" in ''|*[!0-9_]*) continue ;; esac
		stats="$(awk -F',' '
			NF>=6 {
				if (n==0) { t0=$1; s0=$2 }
				t1=$1; s1=$2; p=$3+0
				if (p > maxp) maxp=p
				sump += p; n++
			}
			END {
				if (n==0) exit 1
				printf "%d,%d,%d,%d,%d,%d,%d", t0, t1, s0, s1, maxp, int(sump/n), n
			}
		' "$f" 2>/dev/null)" || continue
		local t0 t1 s0 s1 maxp avgp cnt is_act=0
		IFS=',' read -r t0 t1 s0 s1 maxp avgp cnt <<EOF
$stats
EOF
		[ "$id" = "$active_id" ] && is_act=1
		[ "$first" -eq 0 ] && printf ','
		first=0
		printf '{"id":"%s","start_ts":%d,"end_ts":%d,"start_soc":%d,"end_soc":%d,"max_w10":%d,"avg_w10":%d,"count":%d,"active":%d}' \
			"$(json_esc "$id")" "$t0" "$t1" "$s0" "$s1" "$maxp" "$avgp" "$cnt" "$is_act"
	done
	printf ']}\n'
}

cmd_chg_session_data() {
	mkdir -p "$SESS_DIR" 2>/dev/null
	local req="$1" active_id="" target="" is_live=0
	[ -r "$DATA_DIR/.active_session" ] && active_id="$(cat "$DATA_DIR/.active_session" 2>/dev/null | tr -d '\r\n')"
	if [ -z "$req" ] || [ "$req" = "live" ]; then
		if [ -n "$active_id" ] && [ -s "$SESS_DIR/$active_id.csv" ]; then
			target="$SESS_DIR/$active_id.csv"
			req="$active_id"
			is_live=1
		else
			# Fallback to latest recorded session if unplugged
			target="$(ls -1t "$SESS_DIR"/*.csv 2>/dev/null | head -n 1)"
			[ -n "$target" ] && req="$(basename "$target" .csv)"
		fi
	else
		# Sanitize session id (only digits and underscore)
		case "$req" in
			*[!0-9_]*) echo '{"ok":false,"error":"invalid id"}'; return 1 ;;
		esac
		[ -s "$SESS_DIR/$req.csv" ] && target="$SESS_DIR/$req.csv"
		[ "$req" = "$active_id" ] && is_live=1
	fi

	local online soc fcc rm ibat_ma eta_min=-1
	online="$(rd /sys/class/power_supply/usb/online)"
	soc="$(rd /sys/class/power_supply/battery/capacity)"
	fcc="$(rd /sys/class/oplus_chg/battery/battery_fcc)"
	rm="$(rd /sys/class/oplus_chg/battery/battery_rm)"
	is_uint "$online" || online=0
	is_uint "$soc" || soc=0
	if ! is_uint "$fcc" || [ "$fcc" -le 0 ]; then
		fcc=5800
	fi
	is_uint "$rm" || rm=$((fcc * soc / 100))
	ibat_ma="$(psy_batt_current_ma)"
	if [ "$online" = "1" ] && [ "$soc" -lt 100 ]; then
		# Only estimate ETA when net charging into battery (ibat_ma < -150 mA)
		if [ "$ibat_ma" -lt -150 ]; then
			local chg_ma rem_mah
			chg_ma=$(( -ibat_ma ))
			rem_mah=$((fcc - rm))
			[ "$rem_mah" -lt 0 ] && rem_mah=0
			if [ "$soc" -lt 85 ]; then
				eta_min=$(( (rem_mah * 60 * 115) / (chg_ma * 100) ))
			else
				eta_min=$(( (rem_mah * 60) / chg_ma ))
			fi
			[ "$eta_min" -lt 1 ] && eta_min=1
		elif [ "$ibat_ma" -ge 0 ]; then
			eta_min=-2
		fi
	elif [ "$online" = "1" ] && [ "$soc" -ge 100 ]; then
		eta_min=0
	fi

	if [ -z "$target" ] || [ ! -s "$target" ]; then
		printf '{"ok":true,"id":"","is_live":%d,"online":%d,"eta_min":%d,"elapsed_min":0,"start_soc":%d,"end_soc":%d,"max_w10":0,"avg_w10":0,"points":[]}\n' \
			"$is_live" "$online" "$eta_min" "$soc" "$soc"
		return 0
	fi

	# Downsample to at most 48 bars in awk and emit complete JSON
	awk -F',' -v id="$req" -v live="$is_live" -v online="$online" -v eta="$eta_min" '
		NF>=6 {
			n++
			ts[n]=$1+0; s[n]=$2+0; p[n]=$3+0; v[n]=$4+0; i[n]=$5+0; bt[n]=$6+0
			if (p[n] > maxp) maxp=p[n]
			sump += p[n]
		}
		END {
			if (n==0) {
				printf "{\"ok\":true,\"id\":\"%s\",\"is_live\":%d,\"online\":%d,\"eta_min\":%d,\"elapsed_min\":0,\"start_soc\":0,\"end_soc\":0,\"max_w10\":0,\"avg_w10\":0,\"points\":[]}\n", id, live, online, eta
				exit
			}
			elap = int((ts[n] - ts[1]) / 60)
			if (elap < 0) elap = 0
			avgp = int(sump / n)
			printf "{\"ok\":true,\"id\":\"%s\",\"is_live\":%d,\"online\":%d,\"eta_min\":%d,\"elapsed_min\":%d,\"start_soc\":%d,\"end_soc\":%d,\"max_w10\":%d,\"avg_w10\":%d,\"points\":[", id, live, online, eta, elap, s[1], s[n], maxp, avgp
			maxbars = 48
			if (n <= maxbars) {
				for (k=1; k<=n; k++) {
					if (k>1) printf ","
					printf "[%d,%d,%d,%d]", ts[k], s[k], p[k], bt[k]
				}
			} else {
				for (b=0; b<maxbars; b++) {
					k = int((b * (n - 1)) / (maxbars - 1)) + 1
					if (b>0) printf ","
					printf "[%d,%d,%d,%d]", ts[k], s[k], p[k], bt[k]
				}
			}
			printf "]}\n"
		}
	' "$target" 2>/dev/null
}

cmd_chg_sessions_clear() {
	local active_id="" f id
	[ -r "$DATA_DIR/.active_session" ] && active_id="$(cat "$DATA_DIR/.active_session" 2>/dev/null | tr -d '\r\n')"
	for f in "$SESS_DIR"/*.csv; do
		[ -f "$f" ] || continue
		id="$(basename "$f" .csv)"
		[ "$id" = "$active_id" ] && continue
		rm -f "$f" 2>/dev/null
	done
	klog "charge history cleared by user"
	echo '{"ok":true}'
}

cmd_chg_session_export() {
	local req="$1" active_id="" target=""
	[ -r "$DATA_DIR/.active_session" ] && active_id="$(cat "$DATA_DIR/.active_session" 2>/dev/null | tr -d '\r\n')"
	if [ -z "$req" ] || [ "$req" = "live" ]; then
		if [ -n "$active_id" ] && [ -s "$SESS_DIR/$active_id.csv" ]; then
			target="$SESS_DIR/$active_id.csv"
			req="$active_id"
		else
			target="$(ls -1t "$SESS_DIR"/*.csv 2>/dev/null | head -n 1)"
			[ -n "$target" ] && req="$(basename "$target" .csv)"
		fi
	else
		case "$req" in
			*[!0-9_]*) echo '{"ok":false,"error":"invalid id"}'; return 1 ;;
		esac
		[ -s "$SESS_DIR/$req.csv" ] && target="$SESS_DIR/$req.csv"
	fi
	if [ -z "$target" ] || [ ! -s "$target" ]; then
		echo '{"ok":false,"error":"no session data"}'
		return 1
	fi
	mkdir -p /sdcard/Download 2>/dev/null || true
	local out="/sdcard/Download/bushi_charge_${req}.csv"
	{
		echo "timestamp,time,soc_pct,power_w,vbat_mv,ibat_ma,batt_temp_c,protocol_id"
		awk -F',' 'NF>=6 && $1 ~ /^[0-9]+$/ {
			cmd = "date -d @" $1 " +\"%Y-%m-%d %H:%M:%S\" 2>/dev/null"
			cmd | getline tstr
			close(cmd)
			if (tstr == "") tstr = $1
			bt = $6 + 0
			bt_s = (bt >= -200 && bt <= 1000) ? sprintf("%.1f", bt / 10) : ""
			printf "%s,%s,%s,%.1f,%s,%s,%s,%s\n", $1, tstr, $2, ($3+0)/10, $4, $5, bt_s, ($7 ? $7 : 0)
		}' "$target"
	} > "$out" 2>/dev/null || { echo '{"ok":false,"error":"write failed"}'; return 1; }
	klog "exported charge session to $out"
	printf '{"ok":true,"path":"%s"}\n' "$(json_esc "$out")"
}

cmd_logs_export() {
	mkdir -p /sdcard/Download 2>/dev/null || true
	local out="/sdcard/Download/bushi_log_$(date '+%Y%m%d_%H%M%S' 2>/dev/null).txt"
	if [ -r "$LOG_FILE" ]; then
		cp -f "$LOG_FILE" "$out" 2>/dev/null || { echo '{"ok":false,"error":"write failed"}'; return 1; }
	else
		echo "(empty)" > "$out" 2>/dev/null
	fi
	printf '{"ok":true,"path":"%s"}\n' "$(json_esc "$out")"
}

cmd_logs_get() {
	mkdir -p "$LOG_DIR" 2>/dev/null
	local text=""
	if [ -r "$LOG_FILE" ]; then
		text="$(tail -n 120 "$LOG_FILE" 2>/dev/null | sed 's/\\/\\\\/g; s/"/\\"/g' | awk '{printf "%s\\n", $0}')"
	fi
	printf '{"ok":true,"path":"%s","log":"%s"}\n' "$(json_esc "$LOG_FILE")" "$text"
}

cmd_logs_clear() {
	mkdir -p "$LOG_DIR" 2>/dev/null
	: > "$LOG_FILE" 2>/dev/null
	klog "log cleared by user"
	echo '{"ok":true}'
}


fail() {
	printf '{"ok":false,"error":"%s"}\n' "$(json_esc "$1")"
	exit 1
}

# Match the nested service only. WebUI commands use the same executable.
cv_service_pid() {
	local exe="$CVCHG_DIR/bin/cvchg" pid argv
	for pid in $(pgrep -f "^$exe " 2>/dev/null); do
		[ "$(readlink "/proc/$pid/exe" 2>/dev/null)" = "$exe" ] || continue
		argv="$(tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null)" || continue
		case "$argv" in
			"$exe service "*|"$exe daemon "*) printf '%s\n' "$pid"; return 0 ;;
		esac
	done
	return 1
}

cv_service_running() {
	cv_service_pid >/dev/null
}

cv_stop() {
	local pid i=0
	local last=""
	while pid="$(cv_service_pid)"; do
		[ "$i" -lt 30 ] || return 1
		if [ "$pid" != "$last" ]; then
			kill -TERM "$pid" 2>/dev/null || return 1
			last="$pid"
		fi
		sleep 0.1
		i=$((i + 1))
	done
}

cv_guard() {
	require_driver cvchg
	[ -x "$CVCHG_DIR/bin/cvchg" ] || fail "cvchg binary missing"
	sh "$MODDIR/bin/cvchg_guard.sh" "$CVCHG_DIR/cvchg.conf" service ||
		fail "请检查快充配置及驱动 ABI，升级后请完整重启"
}

cv_start() {
	local i=0 pid
	cv_service_running && return 0
	# Close the lock and WebUI pipes before exec, including on service restart.
	( trap - EXIT; boot_companion_exec cvchg service ) 9>&- </dev/null >/dev/null 2>&1 &
	while [ "$i" -lt 30 ]; do
		if pid="$(cv_service_pid)"; then
			sleep 0.4
			[ "$pid" = "$(cv_service_pid)" ] && return 0
		fi
		i=$((i + 1))
		sleep 0.1
	done
	return 1
}

cv_clear() {
	local response
	response="$(companion cvchg webui clear_forces)" || return 1
	case "$response" in *RESULT=err*|'') return 1 ;; esac
	printf '%s\n' "$response"
}

cv_toggle() {
	local flag="$MODDIR/.cvchg_disabled"
	[ "$#" = 1 ] || fail "invalid toggle"
	case "$1" in
		0)
			touch "$flag" || fail "保存快充禁用标记失败"
			cv_stop || fail "cvchg 服务未退出，开机启动已关闭"
			if [ -d /sys/module/cvchg ] && ! conflict cvchg >/dev/null; then
				cv_clear >/dev/null || fail "cvchg 已停止，清理投票失败"
			fi
			cv_service_running && fail "cvchg 服务仍在运行"
			;;
		1)
			cv_guard
			rm -f "$flag" || fail "移除快充禁用标记失败"
			if ! cv_start; then
				touch "$flag" || fail "cvchg 启动失败，禁用标记写入失败"
				cv_stop || klog "cvchg: 启动超时且无法停止"
				fail "cvchg 启动未确认，已关闭自动启动"
			fi
			;;
		*) fail "invalid toggle" ;;
	esac
	klog "cvchg enabled=$1"
	printf '{"ok":true,"enabled":%s,"running":%s}\n' "$1" "$1"
}

cv_enabled() {
	local on=1 running=0
	[ ! -e "$MODDIR/.cvchg_disabled" ] || on=0
	cv_service_running && running=1
	[ "$running" = "$on" ] || warn "cvchg 开关与运行状态不一致"
	printf '{"ok":true,"enabled":%s,"running":%s%s}\n' "$on" "$running" "$(warning_json)"
}

cv_update() {
	local response arg
	case "$1" in
		start)
			[ ! -e "$MODDIR/.cvchg_disabled" ] || return 0
			cv_guard
			cv_start || fail "cvchg 启动未确认" ;;
		clear_forces) cv_clear || fail "cvchg 清理投票失败" ;;
		restart_service)
			cv_guard
			[ ! -e "$MODDIR/.cvchg_disabled" ] || fail "请先启用 cvchg"
			cv_stop && cv_start || fail "cvchg 重启未确认"
			printf 'RESULT=ok\n' ;;
		set_conf)
			cv_guard
			[ ! -e "$MODDIR/.cvchg_disabled" ] || fail "请先启用 cvchg"
			[ "$#" -gt 1 ] || fail "缺少 cvchg 配置"
			for arg in "$@"; do
				[ "$arg" != set_conf ] || continue
				case "$arg" in *[!A-Z_0-9=]*|*=*=*|=*|*=) fail "cvchg 参数格式无效" ;; esac
			done
			response="$(companion cvchg webui "$@" 9>&-)" || fail "cvchg 配置写入失败"
			case "$response" in *RESULT=err*|'') fail "cvchg 配置未确认" ;; esac
			shift
			for arg in "$@"; do
				awk -F= -v key="${arg%%=*}" -v val="${arg#*=}" '
					{sub(/#.*/,""); gsub(/[[:space:]]/,"")}
					$1 == key { found=1; got=tolower($2) }
					END {
						if (got ~ /^(yes|on|true)$/) got=1
						if (got ~ /^(no|off|false)$/) got=0
						exit !(found && got == val)
					}' "$CVCHG_DIR/cvchg.conf" || fail "cvchg 配置读回不符"
			done
			cv_service_running || fail "cvchg 配置已保存，服务未运行"
			printf '%s\n' "$response" ;;
	esac
}

require_driver() {
	local other
	release_matches || fail "内核版本不匹配，快充/解容需要 $EXPECTED_RELEASE"
	supported && enabled "$MODDIR" || fail "请在 PJZ110 的 7.3 内核上启用模块"
	if other="$(conflict "$1")"; then
		fail "请先停用 $other 并重启"
	fi
}

CMD="$1"
shift || exit 1
case "$CMD" in
	apply_tuning|tuning_set|tuning_reset|walt_set|ufs_set|memcomp_set|thermal_set|thermal_apply|svooc_set|svooc_daemon)
		supported && enabled "$MODDIR" || fail "仅支持 PJZ110 的 7.3 内核" ;;
esac

case "$CMD" in
	overview) cmd_overview "$@" ;;
	tuning_get) cmd_tuning_get ;;
	tuning_set) cmd_tuning_set "$@" ;;
	tuning_reset) cmd_tuning_reset ;;
	walt_get) cmd_walt_get ;;
	walt_set) cmd_walt_set "$@" ;;
	gpu_uv_get)
		[ "$#" = 0 ] || fail "unexpected GPU status arguments"
		gpu_uv_read || fail "invalid GPU status"
		gpu_uv_json ;;
	gpu_uv_set) control_lock gpu cmd_gpu_uv_set "$@" ;;
	gpu_uv_boot) control_lock gpu cmd_gpu_uv_boot "$@" ;;
	gpu_uv_boot_apply) control_lock gpu gpu_boot_apply ;;
	ufs_get) cmd_ufs_get ;;
	ufs_set) cmd_ufs_set "$@" ;;
	sleep_get) cmd_sleep_get ;;
	memcomp_get) cmd_memcomp_get ;;
	memcomp_set) cmd_memcomp_set "$@" ;;
	apply_tuning) apply_tuning ;;
	thermal_get) cmd_thermal_get ;;
	thermal_set) control_lock charge cmd_thermal_set "$@" ;;
	thermal_apply) control_lock charge cmd_thermal_apply ;;
	thermal_reset) control_lock charge cmd_thermal_reset ;;
	chg_sessions) cmd_chg_sessions ;;
	chg_session_data) cmd_chg_session_data "$@" ;;
	chg_sessions_clear) cmd_chg_sessions_clear ;;
	chg_session_export) cmd_chg_session_export "$@" ;;
	logs_get) cmd_logs_get ;;
	logs_clear) cmd_logs_clear ;;
	logs_export) cmd_logs_export ;;
	svooc_get) cmd_svooc_get ;;
	svooc_set) control_lock charge cmd_svooc_set "$@" ;;
	svooc_reset) control_lock charge cmd_svooc_reset ;;
	svooc_daemon) cmd_svooc_daemon ;;
	cvchg_start) control_lock cvchg cv_update start ;;
	cvchg_toggle) control_lock cvchg cv_toggle "$@" ;;
	cvchg_enabled) cv_enabled ;;
	cvchg)
		case "$1" in
			status) companion cvchg webui status ;;
			adv_info) [ "$#" -eq 1 ] || fail "unexpected adv_info arguments"; companion cvchg webui adv_info ;;
			recon) companion cvchg recon ;;
			set_conf|clear_forces|restart_service) control_lock cvchg cv_update "$@" ;;
			*) fail "unknown cvchg command" ;;
		esac
		;;
	uvctl)
		case "$1" in
			status|recon) ;;
			save) require_driver uvctl ;;
			restore) ;;
			*) fail "unknown uvctl command" ;;
		esac
		companion uvctl webui "$@" || exit 1
		case "$1" in
			save) rm -f "$MODDIR/.uvctl_disabled" ;;
			restore) touch "$MODDIR/.uvctl_disabled" ;;
		esac
		;;
	*) fail "unknown command" ;;
esac
