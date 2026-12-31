#!/system/bin/sh
MODDIR="${0%/*}"
. "$MODDIR/bin/common.sh" || exit 1

rc=0
CTL="$MODDIR/bin/bushi_ctl.sh"
# A PID file may survive a reboot. Check its command line before signalling.
if pid="$(daemon_running)"; then
    kill -TERM "$pid" 2>/dev/null || rc=1
fi
# Use the same locks as the daemon cleanup and WebUI. Stop the service before
# clearing its forces so that it cannot reassert them during removal.
sh "$CTL" cvchg_toggle 0 >/dev/null || rc=1
sh "$CTL" svooc_reset >/dev/null || rc=1
sh "$CTL" thermal_reset >/dev/null || rc=1
if [ -e /sys/class/kgsl/kgsl-3d0/bushi_gpu_uv ]; then
    sh "$CTL" gpu_uv_set reset >/dev/null 2>&1 || klog "uninstall: GPU 恢复未确认"
fi

# Allow restoration even after an OTA or kernel rollback.
for part in cvchg uvctl; do
    companion "$part" uninstall || rc=1
done
exit "$rc"
