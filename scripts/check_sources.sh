#!/bin/bash
# Lightweight checks for pushes and pull requests. No kernel source downloads.
set -euo pipefail
cd "$(dirname "$0")/.."
for file in scripts/*.sh tools/*.sh; do bash -n "$file"; done
if [ -d scripts/port_stage ]; then
    for file in scripts/port_stage/*.sh; do
        [ -f "$file" ] || continue
        bash -n "$file"
    done
fi
for file in tools/bushi_power/*.sh tools/bushi_addon/*.sh tools/bushi_addon/bin/*.sh tools/bushi_addon/system/vendor/bin/modprobe; do sh -n "$file"; done
python3 -I - <<'PY'
from pathlib import Path
import re

py_count = 0
for directory in ("scripts", "scripts/port_stage", "tools"):
    d = Path(directory)
    if not d.is_dir():
        continue
    for path in sorted(d.glob("*.py")):
        compile(path.read_bytes(), str(path), "exec")
        py_count += 1

pins = {}
for line in Path("configs/sources.lock").read_text(encoding="utf-8").splitlines():
    name, selector, sha = line.split("\t")
    if name in pins or not re.fullmatch("[0-9a-f]{40}", sha):
        raise SystemExit(f"Invalid or duplicate source revision for {name}")
    if selector.startswith("commit:") and selector[7:] != sha:
        raise SystemExit(f"Inconsistent commit for {name}")
    pins[name] = sha
fetch = Path("scripts/fetch.sh").read_text(encoding="utf-8")
sources = set(re.findall(r'"((?:src/[^|"]+|ref_8550))\|https://', fetch))
sources.update(re.findall(r'\$\(pin (src/[^ ]+) ', fetch))
if sources != pins.keys():
    raise SystemExit(f"Mismatch between sources and lock: {sources ^ pins.keys()}")

# Repository hygiene check: reject personal/local paths and hardcoded LLVM binaries
# (scripts/env.sh and scripts/env_7311.sh may probe /usr/lib/llvm-*/bin directories).
hygiene_exempt = {"scripts/check_sources.sh"}
hygiene_binary_suffixes = {
    ".a", ".afdo", ".bin", ".gz", ".ico", ".img", ".jpeg", ".jpg",
    ".ko", ".o", ".pdf", ".png", ".pyc", ".pyo", ".so", ".tar",
    ".webp", ".xz", ".zip", ".zst",
}
forbidden_patterns = [
    ("personal /home/ path", re.compile(r"/home/")),
    ("WSL /mnt/<drive>/ path", re.compile(r"/mnt/[a-zA-Z]/")),
    ("personal /Users/ path", re.compile(r"/Users/")),
    ("stale build-exp3 path", re.compile(r"build-exp3")),
    ("hardcoded build-7.3.11 path", re.compile(r"build-7\.3\.11")),
    ("local StudioProjects path", re.compile(r"StudioProjects")),
    ("local OP13-builds path", re.compile(r"OP13-builds")),
    ("hardcoded LLVM binary path", re.compile(r"/usr/lib/llvm-[0-9]+/bin/llvm-")),
]

scan_paths = []
for root_dir in ("scripts", "tools", "configs"):
    base = Path(root_dir)
    if not base.is_dir():
        continue
    for path in sorted(base.rglob("*")):
        if path.is_symlink() or not path.is_file():
            continue
        if "__pycache__" in path.parts or path.suffix.lower() in hygiene_binary_suffixes:
            continue
        scan_paths.append(path)
for extra in [Path("README.md"), *sorted(Path(".").glob("TEST-*.md"))]:
    if extra.is_file() and not extra.is_symlink():
        scan_paths.append(extra)

hygiene_errors = []
scanned_count = 0
for path in scan_paths:
    rel = path.as_posix()
    if rel in hygiene_exempt:
        continue
    raw = path.read_bytes()
    if b"\x00" in raw:
        continue
    scanned_count += 1
    text = raw.decode("utf-8", errors="replace")
    for lineno, line in enumerate(text.splitlines(), 1):
        for label, pattern in forbidden_patterns:
            if pattern.search(line):
                hygiene_errors.append(f"{rel}:{lineno}: forbidden {label}: {line.strip()}")

if hygiene_errors:
    raise SystemExit("Repository hygiene check failed:\n" + "\n".join(hygiene_errors))

print(
    f"Script syntax OK ({py_count} Python files), "
    f"{len(pins)} locked source revisions, "
    f"hygiene OK ({scanned_count} files)"
)
PY
for patch in scripts/*7311*.patch perf/exp1/*.patch; do git apply --numstat "$patch" >/dev/null; done
