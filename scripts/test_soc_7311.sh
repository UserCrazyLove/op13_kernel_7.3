#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
case ${VARIANT:-test1} in
    test1) suffix= ; src=$root/src/common ;;
    test2) suffix=-test2 ; src=$root/src/common ;;
    test4) suffix=-test4 ; src=$root/src/common-test4 ;;
    test4b) suffix=-test4b ; src=$root/src/common-test4 ;;
    release) suffix=-release ; src=$root/src/common-test4-mc ;;
    *) exit 2 ;;
esac
out=$root/out/gki-7311$suffix
if [[ $suffix ]]; then export KBUILD_KCONFIG="$out/Kconfig.pjz110"; fi
. "$root/scripts/port_stage/base.sh"
base=$(port_base soc "${SOC_BASE:-}")
release=$([[ ${VARIANT:-test1} == release ]] && echo 7.3.11-bushi.love || echo 7.3.11-bushi.love-${VARIANT:-test1})
if [[ ${VARIANT:-test1} != test4 && ${VARIANT:-test1} != test4b && ${VARIANT:-test1} != release ]]; then test "$(git -C "$src" rev-parse 'HEAD^{tree}')" = 02acd9f48d89ea3de6ece4e01214f010626d5622; fi
test "$(head -1 "$out/include/config/kernel.release")" = "$release"
gki=$(realpath "${1:?provide the installed GKI module root}")
test -d "$gki/lib/modules/$release/kernel"
work=$(mktemp -d "$root/out/soc-7311.XXXXXX")
echo "SoC work: $work"
mkdir "$work/soc"
copy_port "$base" "$work/soc" \
    d46605817eb914bbda210c507bf4771bd5693d1b eb786a0898a378faddaf71913e220fda0610b4ca
(cd "$work/soc"
 export GIT_CEILING_DIRECTORIES="$work"
 opts=()
 # Kernels with ACK clock handoff keep the original qcom sync_state call
 # and the display/GPU clocks explicitly excluded from boot-time holds.
 if grep -q '^void clk_sync_state(' "$src/include/linux/clk-provider.h"; then
     opts+=(--exclude=drivers/clk/qcom/{common,dispcc-sun,gpucc-sun}.c)
 fi
 git apply --check "${opts[@]}" "$root/scripts/soc-7311.patch"
 git apply "${opts[@]}" "$root/scripts/soc-7311.patch"
 cmp drivers/char/hw_random/qcom-rng.c "$src/drivers/char/hw_random/qcom-rng.c"
 test "$(grep -c '^obj-m ' Kbuild)" = 249
)
. "$root/scripts/env_7311.sh"
unset KBUILD_MODPOST_WARN KBUILD_EXTRA_SYMBOLS KBUILD_MODPOST_NOFINAL
python3 -I scripts/verify_gki_7311.py "$gki"
build_soc() {
    make -j"${JOBS:-10}" -C "$src" O="$out" M="$work/soc" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
        LOCALVERSION= KCPPFLAGS=-D__ANDROID_COMMON_KERNEL__ "$@"
}
build_soc modules
dest=$work/stage/lib/modules/$release
mkdir -p "$dest"
cp -a "$gki/lib/modules/$release/kernel" "$dest/"
cp "$out"/modules.{builtin,builtin.modinfo,order} "$dest/"
build_soc modules_install INSTALL_MOD_STRIP=1 INSTALL_MOD_PATH="$work/stage"
depmod -b "$work/stage" -e -E "$out/Module.symvers" "$release" 2>"$work/depmod.log"
if [[ -s "$work/depmod.log" ]]; then
    head -40 "$work/depmod.log" >&2
    exit 1
fi
python3 -I scripts/verify_soc_7311.py "$work"
echo "Verified stage: $work/stage"
