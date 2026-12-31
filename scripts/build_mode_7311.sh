# Shared by the 7.3.11 GKI, external module and boot image entry points.
# The caller sets O. Only the in-tree Image/modules commands use GKI_MAKE.
export OP13_FULL_LTO=${OP13_FULL_LTO-0}
case $OP13_FULL_LTO in
    0) OP13_LTO_CONFIG=(-d LTO_CLANG_FULL -d LTO_CLANG_THIN -d LTO_CLANG_THIN_DIST -e LTO_NONE) ;;
    1) OP13_LTO_CONFIG=(-d LTO_NONE -d LTO_CLANG_THIN -d LTO_CLANG_THIN_DIST -e LTO_CLANG_FULL) ;;
    *) echo 'OP13_FULL_LTO must be 0 or 1' >&2; exit 2 ;;
esac
op13_profile=${CLANG_AUTOFDO_PROFILE:-}
unset CLANG_AUTOFDO_PROFILE

op13_require_mode() {
    local cfg=$1 option disabled='LTO_CLANG_THIN|LTO_CLANG_THIN_DIST'
    local required=(LTO_NONE)
    if [[ $OP13_FULL_LTO == 1 ]]; then
        required=(LTO LTO_CLANG LTO_CLANG_FULL AUTOFDO_CLANG MODVERSIONS MODULE_SIG)
        disabled+='|LTO_NONE'
    else
        disabled+='|LTO|LTO_CLANG|LTO_CLANG_FULL'
    fi
    for option in "${required[@]}"; do
        grep -Fxq "CONFIG_$option=y" "$cfg" || {
            echo "OP13_FULL_LTO=$OP13_FULL_LTO requires CONFIG_$option=y in $cfg. Prepare a matching GKI output tree." >&2
            exit 1
        }
    done
    if grep -Eq "^CONFIG_($disabled)=y$" "$cfg"; then
        echo "Conflicting LTO configuration in $cfg" >&2
        exit 1
    fi
}

# External Kbuild consumes auto.conf. Editing only .config cannot change the
# mode of a previously built kernel or its modules.
op13_require_kernel() {
    op13_require_mode "$O/.config"
    op13_require_mode "$O/include/config/auto.conf"
}

# Record the ABI and signing identity alongside the work directory, outside
# the ramdisk. Old unmarked stages predate the Full LTO option.
op13_gki_identity() {
    printf 'OP13_FULL_LTO=%s\n' "$OP13_FULL_LTO"
    (cd "$O" && sha256sum Module.symvers certs/signing_key.x509) || return 1
    if [[ $OP13_FULL_LTO == 1 ]]; then sha256sum "$O/autofdo.sha256"; fi
}

op13_require_stage() {
    local stamp=$1/op13-gki.id current
    if [[ ! -e $stamp && $OP13_FULL_LTO == 0 ]]; then return 0; fi
    current=$(op13_gki_identity)
    if [[ ! -s $stamp || $(<"$stamp") != "$current" ]]; then
        echo "Missing or incompatible GKI identity in $1. Rebuild this stage for OP13_FULL_LTO=$OP13_FULL_LTO." >&2
        exit 1
    fi
}

# Only the final Image can use the completed GKI's built-in manifest.
# Restrict it to actual stock requests. A missing .ko is never evidence
# of a built-in driver. The initial kernel build has no header dependency.
op13_prepare_builtin_names() {
    local stock=$ROOT/device/op13/stock header=$O/include/generated/op13_builtin_names.h
    test -s "$O/modules.builtin"
    LC_ALL=C awk '
        /\.ko$/ {
            name = $0
            sub(/^.*\//, "", name)
            sub(/\.ko$/, "", name)
            gsub(/-/, "_", name)
            if (name !~ /^[a-zA-Z0-9_]+$/) next
            if (NR == FNR) builtin[name] = 1
            else if (name in builtin) printf "\"%s\",\n", name
        }
    ' "$O/modules.builtin" "$stock/first_stage.load" "$stock/vendor_dlkm.load" \
        "$stock/system_dlkm.load" | LC_ALL=C sort -u > "$header.tmp"
    mv "$header.tmp" "$header"
    GKI_MAKE+=(OP13_BUILTIN_NAMES=y)
}

op13_prepare_gki_make() {
    local action=$1 profile digest
    GKI_MAKE=("${KMAKE[@]}")
    if [[ $action == relink ]]; then op13_prepare_builtin_names; fi
    if [[ $action == relink && $OP13_FULL_LTO == 0 ]] && ! grep -Fxq CONFIG_AUTOFDO_CLANG=y "$O/.config"; then
        return 0
    fi
    profile=$(realpath "${op13_profile:-$ROOT/perf/kernel.afdo}")
    [[ -s $profile && $profile != *[[:space:]]* ]] || {
        echo "Invalid AutoFDO profile path: $profile" >&2
        exit 1
    }
    llvm-profdata show --sample "$profile" >/dev/null
    digest=$(sha256sum "$profile")
    if [[ $action == relink || ( $OP13_FULL_LTO == 1 && -e $O/autofdo.sha256 ) ]]; then
        [[ -s $O/autofdo.sha256 && $(<"$O/autofdo.sha256") == "$digest" ]] || {
            echo "AutoFDO profile differs from the initial GKI build in $O. Prepare a fresh matching GKI." >&2
            exit 1
        }
    else
        printf '%s\n' "$digest" > "$O/autofdo.sha256"
    fi
    GKI_MAKE+=("CLANG_AUTOFDO_PROFILE=$profile")
    if [[ $OP13_FULL_LTO == 1 ]]; then
        # ACK's Makefile.autofdo only passes the sample profile to ThinLTO's
        # linker. Full LTO runs at vmlinux.o. Preserve its optional link map
        # without replacing KBUILD_LDFLAGS or forcing the ThinLTO plugin.
        local flags="--lto-sample-profile=$profile --mllvm=-sample-profile-use-profi=false"
        flags+=' --mllvm=-enable-fs-discriminator=true --mllvm=-improved-fs-discriminator=true'
        GKI_MAKE+=("vmlinux-o-ld-args-y=$flags"' $(if $(CONFIG_BUILTIN_MODULE_RANGES),-Map=$@.map)')
    fi
}

# Keep the signed module available on demand. Its kretprobe names a compiler
# internal function which Full LTO may inline or rename.
op13_hold_fs_log() {
    [[ $OP13_FULL_LTO == 1 ]] || return 0
    local dir=$1 list
    for list in modules.load modules.load.recovery modules.load.charger k618_batch.load k618_batch.unfiltered; do
        [[ -f $dir/$list ]] || continue
        sed -Ei '/^([[:space:]]*|.*\/)f[-_]fs[-_]ipc[-_]log(\.ko)?[[:space:]]*$/d' "$dir/$list"
    done
    sed -Ei '/^softdep k618_load pre:/s/ f_fs_ipc_log\b//g' "$dir/modules.softdep"
    if grep -Eq ':[[:space:]].*/f[-_]fs[-_]ipc[-_]log\.ko([[:space:]]|$)' "$dir/modules.dep" ||
       grep -Eq '[[:space:]](pre|post):.*[[:space:]]f[-_]fs[-_]ipc[-_]log([[:space:]]|$)' "$dir/modules.softdep"; then
        echo 'A dependency could autoload f_fs_ipc_log under Full LTO' >&2
        exit 1
    fi
    grep -Fxq 'blocklist f_fs_ipc_log' "$dir/modules.blocklist" || printf '\nblocklist f_fs_ipc_log\n' >> "$dir/modules.blocklist"
}
