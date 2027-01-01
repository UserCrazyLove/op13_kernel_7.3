"""Prepare the SM8750 Bazel packages and the vendor and audio/camera trees."""

import os
import re
import shutil

from layout import OPLUS, QCOM, copy, expand_links, overlay
from sun_perf import autoconf, configuration

# Dependencies reached by headers as well as by the modules in SPECS.
SHARED = (
    "vendor/oplus/kernel/boot/include", "vendor/oplus/kernel/device_info/device_info",
    "vendor/oplus/kernel/dft", "vendor/oplus/kernel/multimedia/feedback",
    "vendor/qcom/opensource/audio-kernel",
    "vendor/qcom/opensource/bt-kernel", "vendor/qcom/opensource/data-kernel",
    "vendor/qcom/opensource/dataipa", "vendor/qcom/opensource/datarmnet",
    "vendor/qcom/opensource/datarmnet-ext",
)
PERIPHERALS = (
    "vendor/nxp", "vendor/st", "vendor/oplus/hardware/radio", "vendor/oplus/secure",
    "vendor/oplus/sensor/kernel", "vendor/oplus/kernel/boot/bootloader_log",
    "vendor/oplus/kernel/charger", "vendor/oplus/kernel/dfr/include", "vendor/oplus/kernel/graphics",
    "vendor/oplus/kernel/power", "vendor/oplus/kernel/secureguard",
    "vendor/oplus/kernel/touchpanel", "vendor/oplus/kernel/vibrator",
    "vendor/qcom/opensource/eva-kernel", "vendor/qcom/opensource/spu-kernel",
    "vendor/qcom/opensource/video-driver", "vendor/qcom/opensource/wlan",
    "vendor/qcom/opensource/touch-drivers",
)
AUDIO_CAMERA = (
    "vendor/oplus/kernel/charger/v2/include", "vendor/oplus/kernel/charger/bazel/v2/include",
    "vendor/oplus/kernel/camera", "vendor/qcom/opensource/camera-kernel",
    "vendor/qcom/opensource/wlan/platform",
)


def prepare_vendor(sources, tree, root, groups):
    qcom = tree / QCOM
    for directory in qcom.glob("*-devicetree"):
        shutil.rmtree(directory)
    if "vendor" in groups or "audcam" in groups:
        # Evaluate the unmodified Starlark first, including generated headers
        # and the cfg80211 probes. Resolve $(location ...) only at build time.
        sources.export(sources.ack, sources.common, "include/net", "include/linux", "include/uapi/linux")
        settings = sources.temp / "sun.config"
        settings.write_text(configuration(root, soc=True))
        sources.run("bzl_eval.py", tree, sources.temp / "modules.json", OPLUS, QCOM,
                    BZL_KVER="6.6", BZL_KSRC=str(sources.common), OPLUS_FEATURES="",
                    BZL_MACROS=str(tree / "kernel_platform/oplus/bazel"),
                    STOCK_CONFIG=os.pathsep.join((str(settings), str(root / "device/op13/oplus-features.config"))))

    # The first sweep handles callbacks that the generic reference sweep
    # would otherwise change incorrectly. Apply the final API rules last.
    sources.run("vendor_fix618.py", tree / "vendor")
    for directory in sorted((tree / "vendor").iterdir()):
        if directory.is_dir():
            sources.run("k618_fix618.py", directory)
            sources.run("oplus_fix.py", directory)
    sources.run("tp_fix.py", sources.ref, qcom)
    sources.run("vendor_fix618.py", tree / "vendor")
    sources.run("vendor_fix.py", "--if-present", tree)
    if "vendor" in groups:
        sources.export("src/touch-drivers", qcom / "touch-drivers")
        sources.run("k618_fix618.py", qcom / "touch-drivers")
        sources.run("vendor_fix618.py", qcom / "touch-drivers")
        charger_headers(sources, tree / OPLUS / "kernel/charger/bazel")
    if "vendor" in groups or "audcam" in groups:
        sources.export("src/msm8750", sources.temp / "msm", "include/dt-bindings",
                       "drivers/regulator/camera_aw37004")
        # The audio package's 'oplus' directory is a link into the Oplus
        # sources. Copy it after the sweeps, leaving WLAN's internal links.
        audio = qcom / "audio-kernel/oplus"
        if audio.is_symlink():
            target = audio.resolve(strict=True)
            audio.unlink()
            copy(target, audio)


def charger_headers(sources, bazel):
    # The upstream generator stamps the current year in its copyright line.
    # Keep the year of this source release independent of the staging date.
    generator = bazel / "v2/scripts/ic_cfg_parse.py"
    for name in ("oplus_chg_ic_cfg", "oplus_chg_v2_ic_cfg"):
        output = bazel / name
        output.mkdir(exist_ok=True)
        sources.run(generator, "-hd", output / "oplus_chg_ic_cfg.h",
                    "-s", output / "oplus_chg_ic_cfg_str.h", "-df", output / "oplus_chg_ic_auto_debug.h",
                    bazel / "v2/config/oplus_chg_ic.json")
        for header in output.glob("*.h"):
            header.write_bytes(re.sub(rb"(Copyright \(C\) 202[23]-)\d{4}", rb"\g<1>2026", header.read_bytes()))


def late_soc(soc, dest):
    for path in ("drivers/leds/flash/leds-qcom-flash.c", "drivers/leds/leds-qti-flash.c",
                 "drivers/input/misc/qcom-hv-haptics.c", "drivers/input/misc/qcom-hv-haptics-debugfs.h"):
        src = soc / path
        copy(src, dest / src.name)
        if src.suffix == ".c":
            (dest / f"Kbuild.{src.stem}").write_text(f"obj-m += {src.stem}.o\nccflags-y += -I$(src)\n")
    (dest / "Kbuild").write_text("include $(src)/Kbuild.$(OPMOD)\n")


def stage_vendor(sources, tree, dest, group, soc, root):
    overlay(tree, dest)
    copy(sources.temp / "msm/include/dt-bindings", dest / "inc8750/dt-bindings")
    copy(tree / ".bzl_gen", dest / ".bzl_gen")
    (dest / "soc-autoconf.h").write_text(autoconf(configuration(root)))
    for rel in SHARED + (PERIPHERALS if group == "vendor" else AUDIO_CAMERA):
        copy(tree / rel, dest / rel)
    if group == "vendor":
        device = OPLUS / "kernel/device_info"
        for name in ("magnetic_cover", "magtransfer", "oplus_fpga", "pogo_keyboard", "tri_state_key"):
            copy(tree / device / name, dest / device / name)
        # The 7.3 patch supplies real source files in place of these aliases
        # and introduces the thermal package in its entirety.
        for ext in ("c", "h"):
            (dest / device / f"magtransfer/magcvr_notify.{ext}").unlink(missing_ok=True)
        nfc = OPLUS / "kernel/nfc"
        sources.export("src/mods8850", sources.temp / "nfc", nfc)
        target = dest / "vendor/oplus8850/kernel/nfc"
        copy(sources.temp / "nfc" / nfc, target)
        expand_links(target, dest)
        sources.run("k618_fix618.py", target)
        sources.run("vendor_fix618.py", target)
    else:
        late_soc(soc, dest / "late_soc")
        camera = "drivers/regulator/camera_aw37004"
        copy(sources.temp / "msm" / camera, dest / "msm8750" / camera)
        sources.run("k618_fix618.py", dest / "msm8750")
        sources.run("vendor_fix618.py", dest / "msm8750")

    # The old vendor snapshot used package include paths to resolve traces.
    for header in (dest / "vendor").rglob("*.h"):
        if header.is_symlink():
            continue
        data = header.read_bytes()
        if b"TRACE_INCLUDE_PATH" in data:
            header.write_bytes(re.sub(rb"(?m)^(\s*#\s*define[ \t]+\w*TRACE_INCLUDE_PATH[ \t]+)\.[^\s]*",
                                      rb"\1.", data))
    sources.run("vendor_kbuild.py", sources.temp / "modules.json", dest, group,
                root / f"scripts/build_{group}_7311.sh")
