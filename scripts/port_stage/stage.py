"""Stage pristine patch inputs without changing a checkout or running Kbuild.

The compatibility passes come from the last 6.18 scripts (788b5cd^). Run
shared passes only once for 'all', with fresh exports even for a single port.
"""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))  # The entry point runs under python3 -I.

from layout import OPLUS, QCOM, copy, expand_links
from media import stage_media, stage_touch
from sun_perf import autoconf, configuration, kbuild
from vendor import prepare_vendor, stage_vendor

GROUPS = ("soc", "media", "vendor", "audcam")
MARKER = ".op13-port"


class Sources:
    def __init__(self, temp):
        self.temp = temp
        self.pins = {}
        for line in (ROOT / "configs/sources.lock").read_text().splitlines():
            if line.strip() and not line.startswith("#"):
                name, _, revision = line.split()
                self.pins[name] = revision
        self.ack = "src/common-6.18" if "src/common-6.18" in self.pins else "src/common-618"
        if self.ack not in self.pins:
            sys.exit("Missing ACK 6.18 pin for SoC common_sources.bzl in configs/sources.lock")
        self.export("ref_8550", temp / "ref", "kernel-6.18", "provenance/soc-baseline.json",
                    "patches/soc-sm8550.patch")
        self.ref = temp / "ref/kernel-6.18"
        self.common = temp / "common"

    def repo(self, name):
        # src/common may already serve the 7.3 build. Read the locked 6.18
        # object, never the current worktree or a different kernel version.
        candidates = [ROOT / name]
        if name == self.ack:
            candidates.extend(ROOT / alias for alias in ("src/common-6.18", "src/common-618")
                              if alias != name)
        revision = self.pins[name]
        for repo in candidates:
            if (repo / ".git").exists() and subprocess.run(
                ["git", "-C", repo, "rev-parse", "--verify", "-q", revision + "^{commit}"],
                stdout=subprocess.DEVNULL,
            ).returncode == 0:
                return repo
        paths = " or ".join(str(p) for p in candidates)
        sys.exit(f"Missing locked revision {revision} in {paths}. Fetch the pinned sources with bash scripts/fetch.sh.")

    def export(self, name, dest, *paths, revision=None):
        repo = self.repo(name)
        dest.mkdir(parents=True, exist_ok=True)
        command = ["git", "-C", repo, "-c", "core.autocrlf=false", "archive",
                   revision or self.pins[name], "--", *paths]
        with subprocess.Popen(command, stdout=subprocess.PIPE) as archive:
            subprocess.run(["tar", "-xf", "-", "-C", dest], stdin=archive.stdout, check=True)
            if archive.wait():
                raise subprocess.CalledProcessError(archive.returncode, command)

    def run(self, script, *args, **env):
        script = Path(script)
        helpers = self.ref if script.name.startswith("k618_") else HERE
        subprocess.run([sys.executable, "-IB", helpers / script, *args], check=True,
                       cwd=self.temp, env={**os.environ, **env})

    def soc(self, full):
        """Replay fetch.sh's reference integration and build_soc.sh's fixes."""
        tree = self.temp / "src/soc"
        target = json.loads((self.temp / "ref/provenance/soc-baseline.json").read_text())["target_tree"]
        head = subprocess.check_output(["git", "-C", self.repo("src/soc"), "rev-parse", "HEAD^{tree}"],
                                       text=True).strip()
        if head == target:
            self.export("src/soc", tree, revision=target)
        else:
            self.export("src/soc", tree)
            subprocess.run(["git", "apply", "--whitespace=nowarn", self.temp / "ref/patches/soc-sm8550.patch"],
                           cwd=tree, env={**os.environ, "GIT_CEILING_DIRECTORIES": str(tree.parent)}, check=True)
        self.export("src/mods8850", self.temp, OPLUS)
        expand_links(self.temp / OPLUS, self.temp / OPLUS)
        expand_links(tree, self.temp)
        self.run("k618_fix618.py", tree)
        self.export(self.ack, self.common, "drivers/hwmon/hwmon.c")
        self.run("soc_fix.py", tree, self.common)
        if full:
            copy(ROOT / "configs/op13_overrides.bzl", tree / "configs/op13_overrides.bzl")
            header = OPLUS / "kernel/cpu/geas/system/bwmon_geas.h"
            self.export("src/mods8750", self.temp / "geas", header)
            copy(self.temp / "geas" / header, tree / "include/linux/bwmon_geas.h")
            self.common_files(tree)
            (tree / "gen").mkdir(exist_ok=True)
            (tree / "gen/autoconf_vendor.h").write_text(autoconf(configuration(ROOT, soc=True)))
            (tree / "Kbuild").write_text(kbuild())
        return tree

    def common_files(self, tree):
        # common_sources.bzl defines the ACK copies and two patch genrules.
        # The reference's 'copies' command also updates a Git exclude file.
        # Perform only its source operations in this detached directory.
        text = (tree / "common_sources.bzl").read_text()
        copies = re.findall(r'^\s*"([^"\n]+)",', text.split("def define_common_upstream_files")[0], re.M)
        rules = re.findall(r'outs = \["([^"]+)"\],\s*cmd = "patch [^"]*-i \$\(execpath :([^)]+)\) '
                           r'\$\(execpath //common:([^)]+)\)"', text)
        paths = set(copies) | {source for _, _, source in rules}
        # Qualcomm lists some files absent from ACK, as in the reference.
        present = subprocess.check_output(["git", "-C", self.repo(self.ack), "ls-tree", "-r",
                                           "--name-only", self.pins[self.ack], "--", *sorted(paths)],
                                          text=True).splitlines()
        if not present or not rules:
            sys.exit("Could not resolve the SoC common_sources.bzl inputs")
        self.export(self.ack, self.common, *present)
        for path in copies:
            if path in present:
                copy(self.common / path, tree / path)
        for output, patch, source in rules:
            subprocess.run(["patch", "--batch", "-s", "-o", tree / output, "-i", tree / patch,
                            self.common / source], cwd=tree, check=True)
        wireless = tree / "net/wireless"
        certs = "".join(p.read_text() for p in sorted((wireless / "certs").glob("*.hex")))
        (wireless / "shipped-certs.c").write_text(
            '#include "reg.h"\nconst u8 shipped_regdb_certs[] = {\n\n' + certs + '};\n'
            'unsigned int shipped_regdb_certs_len = sizeof(shipped_regdb_certs);\n')


def publish(tree, dest, temp):
    # A failed restage must leave the previous usable directory intact.
    previous = temp / (dest.name + ".previous")
    (tree / MARKER).write_text(dest.name + "\n")
    if dest.exists():
        dest.rename(previous)
    try:
        tree.rename(dest)
    except OSError:
        if previous.exists():
            previous.rename(dest)
        raise
    print(f"Staged {dest}")


def main():
    parser = argparse.ArgumentParser(prog="stage_ports_7311.sh", usage="%(prog)s [soc|media|vendor|audcam|all]")
    parser.add_argument("output", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("group", choices=(*GROUPS, "all"), nargs="?", default="all")
    args = parser.parse_args()
    groups = GROUPS if args.group == "all" else (args.group,)
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    for name in groups:
        dest = out / name
        if dest.is_symlink() or (dest.exists() and not (dest / MARKER).is_file() and
                                 (not dest.is_dir() or any(dest.iterdir()))):
            sys.exit(f"Refusing to replace unmanaged directory {dest}. Select a different OP13_PORT_DIR.")

    with tempfile.TemporaryDirectory(dir=out, prefix=".stage-") as work:
        temp = Path(work)
        sources = Sources(temp)
        trees = {}
        if any(name in groups for name in ("soc", "media", "audcam")):
            soc = sources.soc("soc" in groups)
            trees["soc"] = soc
        if any(name != "soc" for name in groups):
            vendor = temp / "op13"
            sources.export("src/mods8750", vendor, OPLUS, QCOM, "vendor/st", "vendor/nxp",
                           "kernel_platform/oplus/bazel")
            # Materialize the Bazel directory aliases, notably charger/bazel/v2.
            expand_links(vendor / OPLUS, vendor)
            if "media" in groups:
                trees["media"] = temp / "media"
                stage_touch(sources, vendor, trees["media"])
            prepare_vendor(sources, vendor, ROOT, groups)
            if "media" in groups:
                stage_media(sources, vendor, soc, trees["media"], ROOT)
            for name in ("vendor", "audcam"):
                if name in groups:
                    trees[name] = temp / name if name != "vendor" else temp / "peripherals"
                    stage_vendor(sources, vendor, trees[name], name, trees.get("soc"), ROOT)
        for name in groups:
            publish(trees[name], out / name, temp)


if __name__ == "__main__":
    main()
