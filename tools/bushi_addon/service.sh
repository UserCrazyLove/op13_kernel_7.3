#!/system/bin/sh
MODDIR="${0%/*}"
. "$MODDIR/bin/common.sh" || exit 1

CTL="$MODDIR/bin/bushi_ctl.sh"
set_status() {
    klog "$1"
    # The tags are fixed strings. Keep the module description and credits intact.
    sed -i "s|^description=\\(\\[[^]]*\\] *\\)\\{0,1\\}|description=[$1] |" "$MODDIR/module.prop"
}

enabled "$MODDIR" || exit 0
if ! supported; then
    set_status "已自动暂停，仅支持 PJZ110 的 7.3 内核"
    exit 0
fi
while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 2; done
enabled "$MODDIR" || exit 0

# Persist the GPU attempt before submitting it. The guard checks the driver's
# acknowledgement without restarting KGSL or replaying an unconfirmed request.
if [ -e "$MODDIR/data/.gpu_boot" ]; then
    sh "$CTL" gpu_uv_boot_apply || klog "service: GPU 开机应用已跳过或未确认"
fi
sh "$CTL" svooc_daemon </dev/null >/dev/null 2>&1 &
tries=0
while ! daemon_running >/dev/null && [ "$tries" -lt 20 ]; do
    sleep 0.1
    tries=$((tries + 1))
done
guard_status=""
if ! daemon_running >/dev/null; then
    guard_status="，充电温控守护未启动"
    klog "service: 充电温控守护未启动"
    if [ -e "$MODDIR/data/.gpu_boot" ]; then
        sh "$CTL" gpu_uv_set reset >/dev/null || klog "service: GPU 原厂恢复未确认"
    fi
fi

publish_tuning() {
    local msg
    case "$1" in
        0) msg="调优已提交" ;;
        3) msg="调优部分未确认，请查看日志" ;;
        *) msg="部分调优失败，请查看日志"
           klog "apply_tuning: exit=$1" ;;
    esac
    release_matches || msg="$msg，快充和解容因内核版本不匹配已暂停"
    set_status "$msg$guard_status"
}

sh "$CTL" apply_tuning
first_rc=$?
publish_tuning "$first_rc"
(
    sleep 25
    enabled "$MODDIR" || exit 0
    sh "$CTL" apply_tuning
    delayed_rc=$?
    publish_tuning "$delayed_rc"
) &

# UFS read-ahead & SCSI LUN autosuspend are managed via bushi_ctl.sh apply_tuning (apply_ufs)
# with boot-scoped original-value tracking and selective restoration.

# Allowlist state_synced release (other proxy rails can crash).
# Keep the 7 rpmh-regulator allowlist rails intact; let the 5 interconnects + GCC
# sync naturally when a9c000.qcom,qup_uart binds, and only fall back to releasing
# them if that UART remains unbound (e.g., older boot cmdline).
(
    sleep 45
    enabled "$MODDIR" || exit 0
    boot_flag DEEP_SLEEP_SYNC || exit 0
    _reg_list="16500000.rsc:drv@2:rpmh-regulator-cxlvl 16500000.rsc:drv@2:rpmh-regulator-mxlvl 16500000.rsc:drv@2:rpmh-regulator-mmcxlvl 16500000.rsc:drv@2:rpmh-regulator-ldog3 16500000.rsc:drv@2:rpmh-regulator-ldoi3 16500000.rsc:drv@2:rpmh-regulator-ldob12 16500000.rsc:drv@2:rpmh-regulator-ldob13"
    _bus_list="1600000.interconnect 16e0000.interconnect 24100000.interconnect soc:interconnect@0 soc:interconnect@1 100000.clock-controller"
    _rel=0
    for _p in $_reg_list; do
        _sf="/sys/bus/platform/devices/$_p/state_synced"
        if [ -f "$_sf" ] && [ "$(cat "$_sf" 2>/dev/null)" = "0" ]; then
            printf "1" > "$_sf" 2>/dev/null && _rel=$((_rel + 1)) || true
        fi
    done
    _uart_bound=0
    [ -e /sys/bus/platform/devices/a9c000.qcom,qup_uart/driver ] && _uart_bound=1
    if [ -d /sys/bus/platform/devices/a9c000.qcom,qup_uart ] && [ "$_uart_bound" -eq 0 ]; then
        for _p in $_bus_list; do
            _sf="/sys/bus/platform/devices/$_p/state_synced"
            if [ -f "$_sf" ] && [ "$(cat "$_sf" 2>/dev/null)" = "0" ]; then
                printf "1" > "$_sf" 2>/dev/null && _rel=$((_rel + 1)) || true
            fi
        done
    fi
    _ok=0; _unsynced=0; _missing=0
    for _p in $_reg_list $_bus_list; do
        _sf="/sys/bus/platform/devices/$_p/state_synced"
        if [ ! -r "$_sf" ]; then
            _missing=$((_missing + 1))
        elif [ "$(cat "$_sf" 2>/dev/null)" = "1" ]; then
            _ok=$((_ok + 1))
        else
            _unsynced=$((_unsynced + 1))
        fi
    done
    klog "deep_sleep_sync: state_synced=${_ok}/13 unsynced=${_unsynced} missing=${_missing} released=${_rel} uart_bound=${_uart_bound} (vote sync only, not hardware deep sleep)"
) &

if release_matches; then
    ( sh "$CTL" cvchg_start >/dev/null 2>&1 || klog "service: cvchg 未启动，请检查配置、冲突或驱动 ABI" ) &
    boot_companion_exec uvctl service &
else
    klog "当前内核 $(uname -r)，驱动需要 $EXPECTED_RELEASE"
fi
