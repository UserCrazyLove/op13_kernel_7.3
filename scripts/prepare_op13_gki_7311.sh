#!/bin/bash
# Prepare the OnePlus 13 Linux 7.3.11 GKI kernel tree (default: src/common-test4-mc)
# from a verified src/common base (tree 02acd9f48d89ea3de6ece4e01214f010626d5622)
# by applying the OnePlus 13 7.3.11 GKI patch series in order.
# Usage: scripts/prepare_op13_gki_7311.sh [BASE_DIR] [DEST_DIR]
# Optional toggles (default 1): WITH_KSU=0|1 WITH_NOMOUNT=0|1 WITH_SUSFS=0|1
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
BASE=${1:-$ROOT/src/common}
DEST=${2:-$ROOT/src/common-test4-mc}
WITH_KSU=${WITH_KSU:-1}
WITH_NOMOUNT=${WITH_NOMOUNT:-1}
WITH_SUSFS=${WITH_SUSFS:-1}

if [[ $WITH_SUSFS == 1 && $WITH_KSU != 1 ]]; then
    echo "prepare_op13_gki_7311: WITH_SUSFS=1 requires WITH_KSU=1" >&2
    exit 1
fi

test -d "$BASE/.git" || {
    echo "prepare_op13_gki_7311: missing base kernel checkout ($BASE); run bash scripts/prepare_gki_7311.sh first" >&2
    exit 1
}
test ! -e "$DEST" || {
    echo "prepare_op13_gki_7311: destination already exists: $DEST (remove it or pass a different DEST_DIR)" >&2
    exit 1
}

if [[ $WITH_SUSFS == 1 ]]; then
    # Keep src/KernelSU-LKM untouched at its locked pin; apply ksu-7311-op13-susfs.patch
    # in a shared clone so drivers/kernelsu/Kbuild keeps full git history and tags.
    KSU_SRC=$ROOT/src/KernelSU-LKM
    KSU_SUSFS_DIR=$ROOT/src/KernelSU-LKM-susfs
    test -d "$KSU_SRC/.git" || {
        echo "prepare_op13_gki_7311: missing KernelSU checkout ($KSU_SRC); run bash scripts/fetch.sh first" >&2
        exit 1
    }
    KSU_HEAD=$(git -C "$KSU_SRC" rev-parse HEAD)
    if [[ -e $KSU_SUSFS_DIR || -L $KSU_SUSFS_DIR ]]; then
        if [[ -d $KSU_SUSFS_DIR/.git ]] &&
           [[ $(git -C "$KSU_SUSFS_DIR" rev-parse HEAD) == "$KSU_HEAD" ]] &&
           git -C "$KSU_SUSFS_DIR" apply --reverse --check "$ROOT/scripts/ksu-7311-op13-susfs.patch" 2>/dev/null; then
            echo "prepare_op13_gki_7311: reusing $KSU_SUSFS_DIR"
        else
            echo "prepare_op13_gki_7311: destination already exists and does not match $KSU_SRC + ksu-7311-op13-susfs.patch: $KSU_SUSFS_DIR" >&2
            exit 1
        fi
    fi
fi

git clone --shared "$BASE" "$DEST"
git -C "$DEST" switch -c op13-7.3.11

PATCHES=(
    ack-7311-op13-boot.patch
    ack-7311-op13-nvmem.patch
    ack-7311-op13-ucsi.patch
    ack-7311-op13-memcomp.patch
    ack-7311-op13-memcomp-fix.patch
    ack-7311-op13-memcomp-select.patch
    ack-7311-op13-rust-binder.patch
    ack-7311-op13-bore.patch
    ack-7311-op13-f2fs-ptshare.patch
    ack-7311-op13-bbr3.patch
    ack-7311-op13-mm-arm64-backports.patch
    ack-7311-op13-fs-gpio-fixes.patch
    ack-7311-op13-modload-order.patch
    ack-7311-op13-autofdo.patch
    ack-7311-op13-ptshare.patch
    ack-7311-op13-hans.patch
    ack-7311-op13-sched.patch
    ack-7311-op13-midas.patch
    ack-7311-op13-fixes-r6.patch
    ack-7311-op13-runtime-const.patch
    ack-7311-op13-mm-perf.patch
    ack-7311-op13-oryon-tune.patch
    ack-7311-op13-mthp-64k.patch
    ack-7311-op13-ramoops-dt.patch
)
if [[ $WITH_KSU == 1 ]]; then
    PATCHES+=(ack-7311-op13-ksu.patch)
fi
if [[ $WITH_NOMOUNT == 1 ]]; then
    PATCHES+=(ack-7311-op13-nomount.patch)
fi
if [[ $WITH_SUSFS == 1 ]]; then
    PATCHES+=(ack-7311-op13-susfs.patch)
fi

for p in "${PATCHES[@]}"; do
    echo "prepare_op13_gki_7311: applying scripts/$p"
    git -C "$DEST" apply "$ROOT/scripts/$p"
done

if [[ $WITH_SUSFS == 1 ]]; then
    if [[ ! -e $KSU_SUSFS_DIR ]]; then
        git clone --shared "$KSU_SRC" "$KSU_SUSFS_DIR"
        git -C "$KSU_SUSFS_DIR" switch -c op13-susfs "$KSU_HEAD"
        echo "prepare_op13_gki_7311: applying scripts/ksu-7311-op13-susfs.patch -> $KSU_SUSFS_DIR"
        git -C "$KSU_SUSFS_DIR" apply "$ROOT/scripts/ksu-7311-op13-susfs.patch"
    fi
    ln -sfn ../../KernelSU-LKM-susfs/kernel "$DEST/drivers/kernelsu"
fi

echo "prepare_op13_gki_7311: ready -> $DEST"
