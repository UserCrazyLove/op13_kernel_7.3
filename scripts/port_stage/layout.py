"""Create self-contained driver layouts and the SM8750 header overlay."""

from pathlib import Path
import shutil

QCOM = Path("vendor/qcom/opensource")
OPLUS = Path("vendor/oplus")


def copy(source, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    if source.is_dir():
        shutil.copytree(source, dest, symlinks=True)
    else:
        shutil.copy2(source, dest)


def expand_links(tree, boundary):
    """Flatten the vendor include layout inside the export before editing it.

    Some symlinks target unpublished files or other Android projects. Keep
    only links resolvable inside the export. Process file links first so that
    copies of directories also contain the corrected relative includes.
    """
    directories = []
    for link in sorted(tree.rglob("*")):
        if not link.is_symlink():
            continue
        target = link.resolve()
        link.unlink()
        if boundary not in target.parents or not target.exists():
            continue
        if target.is_dir():
            if target not in link.parents:
                directories.append((target, link))
        else:
            copy(target, link)
    for target, link in directories:
        copy(target, link)


# Keep real copies of the SM8750 headers so the stage can be relocated.
HEADERS = {
    "linux/bwmon_geas.h": "cpu/geas/system/bwmon_geas.h",
    "linux/cpufreq_bouncing.h": "cpu/cpufreq_bouncing/cpufreq_bouncing.h",
    "linux/geas_ctrl.h": "cpu/game_opt/geas_ctrl.h",
    "linux/oplus_kevent.h": "secureguard/gki2.0/rootguard_new/oplus_kevent.h",
    "linux/osi_healthinfo.h": "cpu/sched/sched_info/osi_healthinfo.h",
    "linux/pogo_common.h": "device_info/pogo_keyboard/pogo_common.h",
    "linux/task_overload.h": "cpu/oplus_overload/task_overload.h",
    "soc/oplus/device_info.h": "device_info/device_info/device_info.h",
    "soc/oplus/fpga_notify.h": "device_info/oplus_fpga/fpga_notify/fpga_notify.h",
    "soc/oplus/magcvr_notify.h": "device_info/magnetic_cover/magtransfer/magcvr_notify.h",
    "soc/oplus/dfr/oplus_bsp_dfr_ubt.h": "dfr/include/oplus_bsp_dfr_ubt.h",
    "soc/oplus/dfr/theia_send_event.h": "dfr/include/theia_send_event.h",
    "soc/oplus/system/oplus_mm_kevent_fb.h": "multimedia/feedback/common/oplus_mm_kevent_fb.h",
    "soc/oplus/touchpanel_event_notify.h": "touchpanel/touchpanel_notify/touchpanel_event_notify.h",
    "soc/oplus/ufs-oplus-dbg.h": "storage/storage_feature_in_module/common/ufs_oplus_dbg/ufs-oplus-dbg.h",
}


def overlay(vendor, dest):
    kernel = vendor / OPLUS / "kernel"
    inc = dest / "inc"
    for rel, source in HEADERS.items():
        copy(kernel / source, inc / rel)
    for name in ("sa_common.h", "sa_common_struct.h", "sa_group.h", "sa_oemdata.h", "sched_assist.h"):
        copy(kernel / "cpu/sched/sched_assist" / name, inc / "linux" / name)
    soc = inc / "soc/oplus"
    for header in sorted((kernel / "boot/include").glob("*.h")):
        for sub in ("", "boot", "system"):
            copy(header, soc / sub / header.name)
    for name in ("kernel_fb.h", "olc.h"):
        for sub in ("dft", "system"):
            copy(kernel / "dft/include" / name, soc / sub / name)
    copy(vendor / QCOM / "display-drivers/oplus/common/trackpoint/oplus_trackpoint_report.h",
         soc / "oplus_trackpoint_report.h")
    copy(vendor / OPLUS / "sensor/kernel/oplus_trace_sensor/oplus_trace_sensor.h",
         soc / "system/oplus_trace_sensor.h")
    copy(vendor / "vendor/st/opensource/driver/include/uapi/linux/nfc/st_uapi.h", inc / "st_uapi.h")
