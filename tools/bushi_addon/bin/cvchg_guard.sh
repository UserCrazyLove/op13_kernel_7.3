#!/system/bin/sh
# Usage: sh cvchg_guard.sh <conf> install|service|<webui action> [args ...]
# cvchg may observe DDRC, but only uvctl owns shutdown votes in this addon.
conf=$1
action=$2
shift 2
case "$action" in
    set_conf|set_hook)
        for arg in "$@"; do
            case "$arg" in
                UV_*|PPS_55W_UNLOCK=*|pps_unlock_55w*|pps_ibat_target_ma*) exit 1 ;;
            esac
        done
        ;;
    service|restart_service|install) ;;
    *) exit 0 ;;
esac

# Reject active settings from a standalone install before migrating. Missing
# keys use the pinned controller's disabled defaults. Never source user data.
awk -F= '
    { sub(/#.*/, ""); gsub(/[[:space:]]/, "") }
    $1 == "UV_UNLOCK_ENABLE" || $1 == "PPS_55W_UNLOCK" {
        if (NF != 2 || $2 !~ /^(0|false|off|no)$/) exit 1
    }
' "$conf" || exit 1

# An older resident module can survive a soft reboot. A fresh load is
# handled by cvchg's own ABI and insmod crash-loop guards.
if [ "$action" != install ] && [ -d /sys/module/cvchg ]; then
    [ "$(cat /sys/module/cvchg/parameters/ko_abi 2>/dev/null)" = 10 ] || exit 1
fi
exit 0
