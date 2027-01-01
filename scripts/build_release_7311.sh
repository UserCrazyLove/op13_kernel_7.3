#!/bin/bash
# End-to-end release packager for OnePlus 13 (SM8750 / PJZ110) Linux 7.3.11-bushi.love.
# Produces:
#   - out/boot-release/boot-full.img (96 MiB header v4 + AVB hash footer)
#   - out/boot-release/AnyKernel3-OP13-7.3.11-bushi.love.zip (verified with test_ak3.sh)
#   - out/power-7311-release/addon/bushi_addon-v1.0.0-7.3.11-bushi.love.zip (unified WebUI + tuning + cvchg/uvctl)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
REL=7.3.11-bushi.love
C=$ROOT/src/common-test4-mc
O=$ROOT/out/gki-7311-release
B=$ROOT/out/boot-release
T=$B/stage
ST=$ROOT/device/op13/stock
WITH_SUSFS=${WITH_SUSFS:-1}
WITH_DROIDSPACES=${WITH_DROIDSPACES:-1}
DROIDSPACES_OPTS=(SYSVIPC POSIX_MQUEUE PID_NS IPC_NS DEVTMPFS USER_NS MACVLAN NETFILTER_XT_MATCH_RECENT)
. "$ROOT/scripts/build_mode_7311.sh"

. "$ROOT/scripts/env_7311.sh"
test -d "$C" || {
    echo "build_release_7311: missing $C. Run scripts/prepare_gki_7311.sh and scripts/prepare_op13_gki_7311.sh first." >&2
    exit 1
}
mkdir -p "$O"

export KBUILD_KCONFIG="$O/Kconfig.pjz110"
export KBUILD_BUILD_HOST=build-host KBUILD_BUILD_USER=build-user KBUILD_BUILD_VERSION=1
export KBUILD_BUILD_TIMESTAMP="$(git -C "$ROOT/src/common" show -s --format=%cD stable-tip)"
KMAKE=(make -C "$C" O="$O" ARCH=arm64 LLVM=1 LLVM_IAS=1 LOCALVERSION= KCPPFLAGS=-D__ANDROID_COMMON_KERNEL__)

# The module builders and verifiers all use the same fixed release paths.
# Never switch LTO modes in a populated output directory.
exec 8>"$O/.buildlock"
flock -n 8 || { echo "GKI build in progress" >&2; exit 1; }
if [[ -e $O/include/config/auto.conf || -e $O/Module.symvers || -e $O/vmlinux.o ]]; then
    op13_require_mode "$O/include/config/auto.conf"
fi

# Check the pinned scheduler sources before building the GKI.
SCHED_SRC=$(realpath "${SCHED_SRC:-$ROOT/src}")
export SCHED_SRC
for repo in mods8750 msm8750 hmbird; do
    rev=$(awk -v key="src/$repo" '$1 == key {print $3}' "$ROOT/configs/sources.lock")
    [[ $rev =~ ^[0-9a-f]{40}$ ]] && git -C "$SCHED_SRC/$repo" cat-file -e "$rev^{commit}" || {
        echo "build_release_7311: missing $repo@$rev under SCHED_SRC=$SCHED_SRC" >&2
        exit 1
    }
done
for patch in memcomp-select autofdo ptshare hans sched midas fixes-r6 runtime-const mm-perf oryon-tune mthp-64k ramoops-dt; do
    git -C "$C" apply --reverse --check "$ROOT/scripts/ack-7311-op13-$patch.patch" || {
        echo "build_release_7311: check the prepared GKI tree ($patch)" >&2
        exit 1
    }
done
if [[ $WITH_SUSFS == 1 ]]; then
    git -C "$C" apply --reverse --check "$ROOT/scripts/ack-7311-op13-susfs.patch" || {
        echo "build_release_7311: check the prepared GKI tree (susfs)" >&2
        exit 1
    }
    test -f "$C/fs/susfs.c" || {
        echo "build_release_7311: missing $C/fs/susfs.c" >&2
        exit 1
    }
    ksu_kernel=$(realpath -e "$C/drivers/kernelsu") || {
        echo "build_release_7311: missing $C/drivers/kernelsu" >&2
        exit 1
    }
    ksu_dir=$(dirname "$ksu_kernel")
    git -C "$ksu_dir" apply --reverse --check "$ROOT/scripts/ksu-7311-op13-susfs.patch" || {
        echo "build_release_7311: check KernelSU SUSFS tree ($ksu_dir)" >&2
        exit 1
    }
fi

check_release_config() {
    op13_require_mode "$O/.config"
    # Stock ACK excludes gendwarfksyms with LTO and Rust with LTO+BTF.
    # HANS and the scheduler need Rust Binder. Never drop Binder, CRCs or
    # BTF to work around an incompatible prepared kernel.
    if [[ $OP13_FULL_LTO == 1 ]] && ! grep -Fxq CONFIG_ANDROID_BINDER_IPC_RUST=y "$O/.config"; then
        echo 'Full LTO requires a prepared kernel supporting Rust Binder with MODVERSIONS and BTF under LTO. Stock 7.3.11 excludes this combination.' >&2
        exit 1
    fi
    for opt in FUNCTION_ALIGNMENT_16B CRC32_ARCH CRYPTO_CRC32 CRYPTO_CRC32C \
               CRYPTO_GHASH_ARM64_CE CRYPTO_AES_ARM64_CE_BLK CRYPTO_AES_ARM64_CE_CCM \
               CRYPTO_SHA3 CRYPTO_SM3 CRYPTO_SM4_ARM64_CE CRYPTO_SM4_ARM64_CE_BLK \
               CRYPTO_SM4_ARM64_CE_CCM CRYPTO_SM4_ARM64_CE_GCM \
               CRYPTO_LIB_AES_ARCH CRYPTO_LIB_SHA1_ARCH CRYPTO_LIB_SHA256_ARCH \
               CRYPTO_LIB_SHA512_ARCH CRYPTO_LIB_SHA3_ARCH CRYPTO_LIB_SM3_ARCH \
               CRYPTO_LIB_CHACHA_ARCH CRYPTO_LIB_POLY1305_ARCH CRYPTO_LIB_GF128HASH_ARCH CRYPTO_LIB_NH_ARCH \
               PTSHARE PER_VMA_LOCK SPLIT_PTE_PTLOCKS AUTOFDO_CLANG SCHED_BORE \
               SCHED_CLASS_EXT ANDROID_BINDER_IPC_RUST ANDROID_VENDOR_HOOKS CPU_FREQ_TIMES \
               ANDROID_VENDOR_OEM_DATA CGROUP_FREEZER CFS_BANDWIDTH NETFILTER IPV6 \
               PREEMPT_LAZY RCU_LAZY RCU_NOCB_CPU RCU_NOCB_CPU_DEFAULT_ALL WQ_POWER_EFFICIENT_DEFAULT \
               TRANSPARENT_HUGEPAGE TRANSPARENT_HUGEPAGE_MADVISE TRANSPARENT_HUGEPAGE_SHMEM_HUGE_ADVISE \
               BPF_UNPRIV_DEFAULT_OFF HWMON SCSI_UFS_HWMON CONFIGFS_FS \
               PSTORE PSTORE_RAM PSTORE_CONSOLE PSTORE_PMSG PSTORE_COMPRESS \
               MEMCOMP CRYPTO_LZ4 CRYPTO_LZ4HC CRYPTO_ZSTD \
               DEBUG_INFO_BTF_MODULES MODULE_SIG MODVERSIONS; do
        grep -qx "CONFIG_$opt=y" "$O/.config" || {
            echo "build_release_7311: need CONFIG_$opt=y" >&2
            exit 1
        }
    done
    grep -qx 'CONFIG_FUNCTION_ALIGNMENT=16' "$O/.config" || {
        echo 'build_release_7311: need CONFIG_FUNCTION_ALIGNMENT=16' >&2
        exit 1
    }
    grep -qx 'CONFIG_MEMCOMP_DEFAULT_COMPRESSOR="lz4"' "$O/.config" || {
        echo 'build_release_7311: need CONFIG_MEMCOMP_DEFAULT_COMPRESSOR="lz4"' >&2
        exit 1
    }
    for opt in "${DROIDSPACES_OPTS[@]}"; do
        if [[ $WITH_DROIDSPACES == 1 ]]; then
            grep -qx "CONFIG_$opt=y" "$O/.config" || {
                echo "build_release_7311: need CONFIG_$opt=y" >&2
                exit 1
            }
        elif grep -Eq "^CONFIG_$opt=[ym]$" "$O/.config"; then
            echo "build_release_7311: CONFIG_$opt must be disabled" >&2
            exit 1
        fi
    done
    for off in DEVTMPFS_MOUNT TRANSPARENT_HUGEPAGE_SHMEM_HUGE_NEVER \
               HUGETLB_PAGE ZRAM ZSWAP ARM64_SVE ARM64_SME ARM_SPE_PMU \
               PREEMPT RCU_LAZY_DEFAULT_OFF SCHED_SMT SCHED_PROXY_EXEC \
               IOSCHED_BFQ BLK_DEBUG_FS BLK_WBT BLK_CGROUP_IOCOST F2FS_IOSTAT \
               SLUB_DEBUG MEM_ALLOC_PROFILING DEBUG_MEMORY_INIT RCU_TRACE KUNIT DAMON; do
        if grep -Eq "^CONFIG_$off=[ym]$" "$O/.config"; then
            echo "build_release_7311: CONFIG_$off must be disabled" >&2
            exit 1
        fi
    done
}

# Seed a fresh release tree with the test4b GKI baseline before applying release overrides.
if [[ ! -f $O/.config || ! -f $KBUILD_KCONFIG ]]; then
    {
        cat "$C/Kconfig"
        printf '\n'
        cat "$ROOT/configs/Kconfig.7311-media"
    } > "$KBUILD_KCONFIG"
fi
if [[ ! -f $O/.config ]]; then
    "${KMAKE[@]}" gki_defconfig
    GKI_MODS="MTD MTD_BLKDEVS MTD_BLOCK MTD_OOPS MTD_BLOCK2MTD MTD_OF_PARTS USB_EHSET_TEST_FIXTURE IR_SPI IIO_BUFFER_CB TLS PTP_1588_CLOCK_KVM DRM_LONTIUM_LT9611UXC COMMON_CLK_SCMI"
    NF_SW="IP_NF_TARGET_TTL IP6_NF_TARGET_HL NETFILTER_XT_MATCH_ADDRTYPE IP6_NF_NAT IP6_NF_TARGET_MASQUERADE IP_SET IP_SET_HASH_IP IP_SET_HASH_NET IP_SET_HASH_IPPORT IP_SET_HASH_NETPORT IP_SET_LIST_SET NETFILTER_XT_SET"
    cfg_args=()
    for opt in $GKI_MODS; do cfg_args+=(-m "$opt"); done
    for opt in $NF_SW; do cfg_args+=(-e "$opt"); done
    "$C/scripts/config" --file "$O/.config" \
        "${cfg_args[@]}" \
        -d STATIC_USERMODEHELPER \
        -e DEBUG_INFO_BTF -e MODULE_ALLOW_BTF_MISMATCH -e MEMCG_V1 \
        -e RUST -e GENDWARFKSYMS -d MODULE_SIG_SHA1 -e MODULE_SIG_SHA256 \
        --set-val LOG_BUF_SHIFT 18 \
        -m CORESIGHT -e PID_IN_CONTEXTIDR -e CMDLINE_EXTEND \
        -e TMPFS_XATTR -e TMPFS_POSIX_ACL -e RD_ZSTD -e PSTORE_RAM \
        -d CFI -d KASAN -d KFENCE -d SHADOW_CALL_STACK -d HARDENED_USERCOPY \
        -d UBSAN -d FORTIFY_SOURCE -d PANIC_ON_OOPS
fi

# 1. Build 7.3.11-bushi.love GKI Image + signed modules
GKI_STAGE=$ROOT/out/modules-7311-release
GKI_CMDLINE=$(sed -n 's/^CONFIG_CMDLINE="\(.*\)"$/\1/p' "$C/arch/arm64/configs/gki_defconfig")
# Disable SLUB_DEBUG (never enabled at runtime) and MEM_ALLOC_PROFILING (off by default)
# to remove slab debug and allocation-profiling overhead from hot paths (palazik a4e2a43e2976 / walunt236).
# A rejected Kconfig choice can silently remove Rust and its dependents.
# Keep the original seed intact when preparation fails.
if [[ $OP13_FULL_LTO == 1 ]]; then
    seed_config=$(<"$O/.config")
    trap 'printf "%s\n" "$seed_config" > "$O/.config"' EXIT
fi
droidspaces_cfg_args=(-d DEVTMPFS_MOUNT)
for opt in "${DROIDSPACES_OPTS[@]}"; do
    if [[ $WITH_DROIDSPACES == 1 ]]; then
        droidspaces_cfg_args+=(-e "$opt")
    else
        droidspaces_cfg_args+=(-d "$opt")
    fi
done
"$C/scripts/config" --file "$O/.config" \
    "${OP13_LTO_CONFIG[@]}" \
    "${droidspaces_cfg_args[@]}" \
    --set-str LOCALVERSION "-bushi.love" \
    -d LOCALVERSION_AUTO \
    -d ZRAM -d ZSWAP \
    -e MEMCOMP --set-str MEMCOMP_DEFAULT_COMPRESSOR lz4 -d MEMCOMP_DEBUG_STATS \
    -e ZSMALLOC --set-val ZSMALLOC_CHAIN_SIZE 16 -d ZSMALLOC_STAT \
    -e CRYPTO_LZ4 -e CRYPTO_LZ4HC -e CRYPTO_ZSTD \
    -e CRYPTO_AES_ARM64_CE_CCM -e CRYPTO_SHA3 -e CRYPTO_SM3 -e CRYPTO_CRC32 -e CRYPTO_CRC32C \
    -e CRYPTO_SM4_ARM64_CE -e CRYPTO_SM4_ARM64_CE_BLK -e CRYPTO_SM4_ARM64_CE_CCM -e CRYPTO_SM4_ARM64_CE_GCM \
    -d ARM64_SVE -d ARM64_SME -d ARM_SPE_PMU \
    -d PREEMPT -e PREEMPT_LAZY -d SCHED_SMT -d SCHED_PROXY_EXEC \
    -e RCU_LAZY -d RCU_LAZY_DEFAULT_OFF -e RCU_NOCB_CPU -e RCU_NOCB_CPU_DEFAULT_ALL \
    -e WQ_POWER_EFFICIENT_DEFAULT \
    -e SCHED_BORE -e SCHED_CLASS_EXT -e AUTOFDO_CLANG -e CPU_FREQ_TIMES \
    -d HUGETLBFS -e PTSHARE \
    -e TRANSPARENT_HUGEPAGE -e TRANSPARENT_HUGEPAGE_MADVISE \
    -d TRANSPARENT_HUGEPAGE_SHMEM_HUGE_NEVER -e TRANSPARENT_HUGEPAGE_SHMEM_HUGE_ADVISE \
    -e BPF_UNPRIV_DEFAULT_OFF -e HWMON -e SCSI_UFS_HWMON -e CONFIGFS_FS \
    -e PSTORE -e PSTORE_RAM -e PSTORE_CONSOLE -e PSTORE_PMSG -e PSTORE_COMPRESS \
    -d IOSCHED_BFQ -d BLK_DEBUG_FS -d BLK_WBT -d BLK_CGROUP_IOCOST -d F2FS_IOSTAT \
    -d SLUB_DEBUG -d MEM_ALLOC_PROFILING -d DEBUG_MEMORY_INIT -d RCU_TRACE -d KUNIT -d DAMON \
    --set-str INITRAMFS_SOURCE "" \
    --set-str CMDLINE "$GKI_CMDLINE"
"${KMAKE[@]}" olddefconfig > /dev/null
check_release_config
op13_prepare_gki_make build
trap - EXIT
"${GKI_MAKE[@]}" -j"$JOBS" Image modules
op13_require_kernel
test "$(head -1 "$O/include/config/kernel.release")" = "$REL"
rm -rf "$GKI_STAGE" && mkdir -p "$GKI_STAGE"
"${GKI_MAKE[@]}" -j"$JOBS" modules_install INSTALL_MOD_STRIP=1 INSTALL_MOD_PATH="$GKI_STAGE"
VARIANT=release python3 -I "$ROOT/scripts/verify_gki_7311.py" "$GKI_STAGE"

# 2. Build & verify the 407 base modules (SoC 248 + Media 36 + Vendor 59 + Audcam 64)
# and the separately verified OP13 vendor additions.
export VARIANT=release
op13_gki_identity > "$GKI_STAGE/op13-gki.id"
bash "$ROOT/scripts/test_soc_7311.sh" "$GKI_STAGE" | tee "$ROOT/out/release-soc.log"
SOC_WORK=$(sed -n 's/^SoC work: //p' "$ROOT/out/release-soc.log" | tail -1)
test -s "$SOC_WORK/verified.tsv"
op13_require_stage "$GKI_STAGE"
op13_gki_identity > "$SOC_WORK/op13-gki.id"
bash "$ROOT/scripts/test_media_7311.sh" "$SOC_WORK" | tee "$ROOT/out/release-media.log"
MEDIA_WORK=$(sed -n 's/^Media work: //p' "$ROOT/out/release-media.log" | tail -1)
bash "$ROOT/scripts/test_vendor_7311.sh" "$SOC_WORK" "$MEDIA_WORK" | tee "$ROOT/out/release-vendor.log"
VENDOR_WORK=$(sed -n 's/^Vendor work: //p' "$ROOT/out/release-vendor.log" | tail -1)
bash "$ROOT/scripts/test_audcam_7311.sh" "$SOC_WORK" "$VENDOR_WORK" | tee "$ROOT/out/release-audcam.log"
AUDCAM_WORK=$(sed -n 's/^Audcam work: //p' "$ROOT/out/release-audcam.log" | tail -1)
op13_require_kernel
op13_require_stage "$AUDCAM_WORK/logs"
MOD_SRC=$AUDCAM_WORK/stage/lib/modules/$REL

# 3. Build helpers & stage module layer
PROD_CMDLINE="op13_modload_tolerate=1 driver_async_probe=synaptics_tcm_spi,synaptics_tcm_hbp oplus_bsp_synaptics_tcm2.async_probe=1 msm_drm.k618_bl_level=1433 log_buf_len=16M sysctl.kernel.panic_on_oops=0 panic=5 android_arch_task_struct_size=512 erofs.reserved_pages=64 restrict_cma_redirect=false sysctl.kernel.sched_util_clamp_min_rt_default=0 fw_devlink=on"

rm -rf "$B" && mkdir -p "$T/rd/lib/modules" "$T/mods/lib/modules/$REL/kernel" "$B/helpers" "$B/tango32"
cp "$ROOT/modules/k618_load.c" "$B/helpers/"
echo "obj-m += k618_load.o" > "$B/helpers/Kbuild"
"${KMAKE[@]}" M="$B/helpers" modules
cp "$ROOT/modules/tango32/tango32.c" "$ROOT/modules/tango32/tango32.h" "$B/tango32/"
echo "obj-m += tango32.o" > "$B/tango32/Kbuild"
"${KMAKE[@]}" M="$B/tango32" modules
clang --target=aarch64-linux-gnu -O2 -nostdlib -static -ffreestanding -fno-stack-protector \
    -fuse-ld=lld -Wl,--build-id=none -s -o "$T/rd/k618_umh" "$ROOT/modules/k618_umh.c"
chmod 755 "$T/rd/k618_umh"

K=$T/mods/lib/modules/$REL/kernel
SIGN() { "$O/scripts/sign-file" sha256 "$O/certs/signing_key.pem" "$O/certs/signing_key.x509" "$1"; }
for f in "$MOD_SRC/updates/"*.ko; do cp "$f" "$K/$(basename "$f")"; done
for f in "$B/helpers/k618_load.ko" "$B/tango32/tango32.ko"; do
    llvm-strip --strip-debug -o "$K/$(basename "$f")" "$f"
    SIGN "$K/$(basename "$f")"
done

DROP="governor_msm_adreno_tz governor_gpubw_mon oplus_bsp_memleak_detect qcom-dload-mode qcom_dynamic_ramoops qcom_wdt_core gh_virt_wdt"
mods_drop=$(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$ROOT/device/op13/mods-drop.txt")
for d in $mods_drop $DROP; do
    rm -f "$K/$d.ko" "$K/${d//-/_}.ko" "$K/${d//_/-}.ko"
done

canon() { basename "$1" .ko | tr '-' '_'; }
declare -A HAVE DROP_SET
for f in "$K"/*.ko; do HAVE[$(canon "$f")]=1; done
for d in $mods_drop $DROP; do DROP_SET[${d//-/_}]=1; done
while read -r f; do
    c=$(canon "$f")
    [ -n "${HAVE[$c]:-}" ] && continue
    [ -n "${DROP_SET[$c]:-}" ] && continue
    cp "$f" "$K/"
    HAVE[$c]=1
done < <(find "$MOD_SRC/kernel" -name '*.ko' | sort)

# The Audcam manifest covers the base vendor set only. Take additions
# exclusively from the freshly verified sibling stage of that same build.
vendor_root=$(realpath -e "$VENDOR_WORK")
oplus_stage=$(realpath -e "$vendor_root/oplus")
[[ $(realpath -e "$AUDCAM_WORK/vendor_work") == "$vendor_root" &&
   ${oplus_stage%/*} == "$vendor_root" && ${oplus_stage##*/} == oplus.?????? &&
   -s $vendor_root/logs/op13-gki.id && -s $oplus_stage/verified.tsv ]] || {
    echo 'Missing or unrelated OP13 vendor stage' >&2
    exit 1
}
op13_require_stage "$vendor_root/logs"
oplus_modules=(oplus_network_vnet.ko oplus_bsp_waker_identify.ko oplus_bsp_midas.ko)
cmp -s "$oplus_stage/oplus.list" <(printf '%s\n' "${oplus_modules[@]}") || {
    echo 'Unexpected OP13 vendor module manifest' >&2
    exit 1
}
# Preserve the signed bytes verified by verify_soc_7311.py. The stock
# vendor_dlkm list already declares these modules for the batch loader.
for base in "${oplus_modules[@]}"; do
    c=$(canon "$base")
    [[ -z ${HAVE[$c]:-} && -z ${DROP_SET[$c]:-} ]] || {
        echo "Duplicate or excluded OP13 module: $base" >&2
        exit 1
    }
    digest=$(awk -F '\t' -v name="$base" '$1 == name {print $3}' "$oplus_stage/verified.tsv")
    cp "$oplus_stage/signed/$base" "$K/$base"
    [[ $digest =~ ^[0-9a-f]{64}$ && $(sha256sum < "$K/$base") == "$digest  -" ]] || {
        echo "OP13 module differs from verified stage: $base" >&2
        exit 1
    }
    HAVE[$c]=1
done

# Build the OP13 additions against the same GKI and final module providers.
for group in sched hans; do
    bash "$ROOT/scripts/build_${group}_7311.sh" "$K" "$SOC_WORK" "$MEDIA_WORK" "$VENDOR_WORK" "$AUDCAM_WORK"
done

cp "$O/modules.builtin" "$O/modules.builtin.modinfo" "$T/mods/lib/modules/$REL/"
depmod -b "$T/mods" -F "$O/System.map" -e "$REL" 2> "$B/depmod.err" || {
    head -40 "$B/depmod.err" >&2
    exit 1
}
M=$T/mods/lib/modules/$REL
cp "$K"/*.ko "$T/rd/lib/modules/"
sed -e 's|kernel/|/lib/modules/|g' "$M/modules.dep" > "$T/rd/lib/modules/modules.dep"
cp "$M/modules.alias" "$M/modules.softdep" "$M/modules.builtin" "$M/modules.builtin.modinfo" "$T/rd/lib/modules/"

# Defer vendor scheduler initialization to the dependency-sorted
# batch, ahead of HMBird and HANS, outside parallel first-stage init.
cat > "$B/late-extras.list" <<'EOF'
sched-walt
cpu_mpam
sched-penalty
cpufreq_bouncing
oplus_bsp_sched_assist
oplus_bsp_frame_boost
oplus_bsp_task_overload
oplus_bsp_close_loop
oplus_bsp_sched_ext
oplus_sys_hans
kernel_fb
oplus_mm_kevent
oplus_mm_kevent_fb
oplus_magcvr_notify
oplus_magnetic_cover
oplus_magcvr_ak09973
oplus_magcvr_mkh100a
oplus_magcvr_mxm1120
oplus_bsp_tri_key
oplus_ak09970
oplus_secure_common
oplus_bsp_uff_fp_driver
haptic_feedback
oplus_haptic
oplus_sensor_deviceinfo
oplus_sensor_feedback
oplus_sensor_interact
oplus_sensor_ir_core
oplus_sensor_kookong_ir_spi
oplus_nfc
nxp-nci
stm_nfc_i2c
stm_st54se_gpio
oplus_power_hook
oplus_rpmh_statics
oplus_standby_netlink
oplus_subsys_sleep_monitor
oplus_mdmrst
oplus_sync_fence
oplus_cfg
ufcs_class
test_kit
oplus_chg_v2
oplus_gauge_i2c_rst
oplus_wireless_pen
EOF

mkdir -p "$B/full"
python3 -I "$ROOT/scripts/mklists.py" "$T/rd/lib/modules" "$ST" "$B/full" "$B/late-extras.list"
op13_hold_fs_log "$T/rd/lib/modules"
python3 -I "$ROOT/scripts/hold_trace_7311.py" "$T/rd/lib/modules" "$B/full"
# Use the same boot-critical providers as build_bootimg. A stock .ko
# left on the second-stage partitions cannot replace a missing port.
for name in smcinvoke_dlkm qseecom_dlkm si_core_module mem_object msm_drm msm_kgsl \
            qcom_ice ufshcd-crypto-qti oplus_mdmfeature dwc3-msm usb_f_gsi tango32; do
    [[ -s $T/rd/lib/modules/$name.ko ]] || {
        echo "Missing boot-critical OP13 module: $name.ko" >&2
        exit 1
    }
done
# BinderStats must be available to servicemanager before the ramdisk goes away.
grep -Fxq oplus_bsp_midas.ko "$T/rd/lib/modules/k618_batch.load" || {
    echo 'Missing MIDAS in the OP13 boot batch' >&2
    exit 1
}
python3 -I "$ROOT/scripts/check_op13_load_7311.py" "$T/rd/lib/modules"
python3 -I - "$T/rd/lib/modules" <<'PY'
from pathlib import Path
import sys
rd = Path(sys.argv[1])
order = [l.strip() for l in (rd / "modules.load").read_text().splitlines() if l.strip()]
order += [l.strip() for l in (rd / "k618_batch.load").read_text().splitlines() if l.strip()]
pos = {name: idx for idx, name in enumerate(order)}
for need in ("msm_hw_fence.ko", "synx-driver.ko", "msm_drm.ko", "msm_kgsl.ko"):
    if need not in pos:
        raise SystemExit(f"boot load order check failed: missing {need}")
if not (pos["msm_hw_fence.ko"] < pos["synx-driver.ko"] < pos["msm_drm.ko"] and pos["synx-driver.ko"] < pos["msm_kgsl.ko"]):
    raise SystemExit(f"boot load order mismatch: { {k: pos[k] for k in ('msm_hw_fence.ko','synx-driver.ko','msm_drm.ko','msm_kgsl.ko')} }")
print(f"boot load order OK: msm_hw_fence({pos['msm_hw_fence.ko']}) < synx-driver({pos['synx-driver.ko']}) < msm_drm({pos['msm_drm.ko']}), msm_kgsl({pos['msm_kgsl.ko']})")
PY
python3 -I "$ROOT/scripts/k618_stage_crc.py" --strict "$O/Module.symvers" "$T/rd/lib/modules" | tee "$B/crc.txt"

# 4. Pack initramfs + relink Image with KernelSU + NoMount + SUSFS + EMBED_CMDLINE
(cd "$T/rd" && find . -print0 | LC_ALL=C sort -z | cpio --null -H newc -o --owner=0:0 2>/dev/null) > "$B/initramfs-release.cpio"
cp "$O/Module.symvers" "$B/Module.symvers.before"

export KBUILD_KCONFIG="$B/Kconfig.release"
{ printf '%s\n' "$(<"$O/Kconfig.pjz110")"; printf '\nsource "drivers/kernelsu/Kconfig"\n'; printf '\nsource "fs/nomount/Kconfig"\n'; } > "$KBUILD_KCONFIG"
# Restoring KBUILD_KCONFIG to Kconfig.pjz110 causes olddefconfig to strip all
# CONFIG_KSU*, CONFIG_KSU_SUSFS*, and CONFIG_NOMOUNT* symbols from $O/.config.
restore_cfg() {
    export KBUILD_KCONFIG="$O/Kconfig.pjz110"
    "$C/scripts/config" --file "$O/.config" --set-str INITRAMFS_SOURCE "" --set-str CMDLINE "$GKI_CMDLINE"
    "${KMAKE[@]}" olddefconfig > /dev/null 2>&1 || true
}
trap restore_cfg EXIT

SUSFS_OPTS=(
    KSU_SUSFS
    KSU_SUSFS_SUS_PATH
    KSU_SUSFS_SUS_MOUNT
    KSU_SUSFS_SUS_KSTAT
    KSU_SUSFS_SPOOF_UNAME
    KSU_SUSFS_ENABLE_LOG
    KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS
    KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG
    KSU_SUSFS_OPEN_REDIRECT
    KSU_SUSFS_SUS_MAP
    KSU_SUSFS_PRIORITY_UID_FILTER
)
susfs_cfg_args=(-d KSU_SUSFS)
if [[ $WITH_SUSFS == 1 ]]; then
    susfs_cfg_args=()
    for opt in "${SUSFS_OPTS[@]}"; do
        susfs_cfg_args+=(-e "$opt")
    done
fi

"$C/scripts/config" --file "$O/.config" \
    --set-str INITRAMFS_SOURCE "$B/initramfs-release.cpio" \
    -d INITRAMFS_FORCE \
    -e RD_ZSTD -e INITRAMFS_COMPRESSION_ZSTD \
    -e KSU "${susfs_cfg_args[@]}" \
    --set-str CMDLINE "$GKI_CMDLINE $PROD_CMDLINE"
"${KMAKE[@]}" olddefconfig > /dev/null
check_release_config
grep -qx 'CONFIG_KSU=y' "$O/.config" || {
    echo "build_release_7311: need CONFIG_KSU=y" >&2
    exit 1
}
if [[ $WITH_SUSFS == 1 ]]; then
    for opt in "${SUSFS_OPTS[@]}"; do
        grep -qx "CONFIG_$opt=y" "$O/.config" || {
            echo "build_release_7311: need CONFIG_$opt=y" >&2
            exit 1
        }
    done
fi
op13_require_stage "$AUDCAM_WORK/logs"
cp "$O/.config" "$B/config-release"
sha256sum -c "$O/autofdo.sha256"
cp "$O/autofdo.sha256" "$B/"
op13_prepare_builtin_names
"${GKI_MAKE[@]}" -j"$JOBS" security/selinux/
"${GKI_MAKE[@]}" -j"$JOBS" Image
python3 -I - "$O/arch/arm64/boot/Image" "$B/config-release" <<'PY'
from pathlib import Path
import sys
import zlib

image = Path(sys.argv[1]).read_bytes()
if zlib.decompress(image[image.index(b"IKCFG_ST") + 8:], 31) != Path(sys.argv[2]).read_bytes():
    raise SystemExit("final Image config differs from config-release")
PY
cmp -s <(awk -F'\t' '$3 == "vmlinux"' "$B/Module.symvers.before" | sort) <(sort "$O/vmlinux.symvers")
op13_require_kernel
op13_gki_identity > "$B/op13-gki.id"
cp "$O/arch/arm64/boot/Image" "$B/Image.full"
restore_cfg
trap - EXIT

# 5. Pack temporary boot-fasttest.img (unpadded v4) + 96 MiB boot-full.img with AVB hash footer
BOOT_PART=$((96 * 1024 * 1024))
python3 "$ROOT/tools/mkbootimg/mkbootimg.py" --header_version 4 --kernel "$B/Image.full" \
    --cmdline "$PROD_CMDLINE" -o "$B/boot-full.img"
cp "$B/boot-full.img" "$B/boot-fasttest.img"
AVB=$ROOT/tools/avb
avb_prop() { sed -n "s/^$1=//p" "$ST/avb-boot.txt"; }
python3 -I "$AVB/avbtool.py" add_hash_footer --image "$B/boot-full.img" --partition_size "$BOOT_PART" \
    --partition_name boot --algorithm SHA256_RSA4096 --key "$AVB/testkey_rsa4096.pem" \
    --prop "com.android.build.boot.os_version:$(avb_prop os_version)" \
    --prop "com.android.build.boot.fingerprint:$(avb_prop fingerprint)" \
    --prop "com.android.build.boot.security_patch:$(avb_prop security_patch)"
python3 -I "$AVB/avbtool.py" info_image --image "$B/boot-full.img" > "$B/boot-full.img.avb.txt"

# 6. Pack AnyKernel3 zip & verify
VARIANT=release bash "$ROOT/scripts/build_ak3_7311.sh"
bash "$ROOT/scripts/test_ak3.sh" "$B/AnyKernel3-OP13-$REL.zip"

# 7. Optional: build & verify bushi_addon (unified WebUI + tuning + cvchg v2.4.3 + uvctl v13.0.0)
if [[ ${BUILD_ADDON:-${BUILD_POWER:-1}} == 1 ]]; then
    export OP13_POWER_TARGET=release USE_CCACHE=0
    bash "$ROOT/scripts/build_cvchg.sh"
    bash "$ROOT/scripts/build_uvctl.sh"
    python3 -I "$ROOT/scripts/build_addon_7311.py" --release
    python3 -I "$ROOT/scripts/check_addon_7311.py"
fi

echo "build_release_7311: OK ($REL)"
