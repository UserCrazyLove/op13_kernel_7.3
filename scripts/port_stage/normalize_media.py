"""Make media trace includes relative to MEDIA_SRC, preserving CRLF headers."""

import re
import sys
from pathlib import Path


def normalize(root):
    for name in (
        "board/fpga_monitor/fpga_trace.h",
        "inc/frame_boost/frame_boost_trace.h",
        "inc/sched_assist/cputime.h",
        "inc/sched_assist/trace_sched_assist.h",
        "vendor/qcom/opensource/display-drivers/msm/sde/sde_trace.h",
        "vendor/qcom/opensource/display-drivers/rotator/sde_rotator_trace.h",
        "touch/synaptics_hbp/touchpanel_healthinfo/touchpanel_stats.h",
    ):
        path = root / name
        directory = Path(name).parent.as_posix().encode()
        data, count = re.subn(
            rb"(?m)^([ \t]*#[ \t]*define[ \t]+TRACE_INCLUDE_PATH[ \t]+)[^\r\n]+",
            lambda m: m[1] + directory, path.read_bytes(),
        )
        if not count:
            raise ValueError(f"Missing TRACE_INCLUDE_PATH in {path}")
        path.write_bytes(data)

    kbuild = root / "touch/synaptics_hbp/Kbuild"
    data = re.sub(
        rb"(?<!\S)-I\S*/oplus_touchscreen_v2(?=/touchpanel_notify(?:\s|$)|\s|$)",
        b"-I$(src)/../oplus_touchscreen_v2", kbuild.read_bytes(),
    )
    kbuild.write_bytes(data)


if __name__ == "__main__":
    normalize(Path(sys.argv[1]))
