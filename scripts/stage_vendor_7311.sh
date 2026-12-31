#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export VARIANT=${VARIANT:-test2}
work=$(realpath "$1")
media_work=$(realpath "$2")
out=$PWD/out/gki-7311-$VARIANT
release=$([[ $VARIANT == release ]] && echo 7.3.11-bushi.love || echo 7.3.11-bushi.love-$VARIANT)
export PATH=/usr/lib/llvm-22/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

rm -rf "$work/stage" "$work/soc" "$work/media"
cp -a "$media_work/stage" "$work/stage"
cp -a "$media_work/soc" "$work/soc"
cp "$media_work/media.dirs" "$work/media.dirs"
ln -sfn "$media_work/media" "$work/media"

sign_vendor_module() {
    local ko=$1 file=$2
    llvm-strip --strip-debug -o "$file" "$ko"
    "$out/scripts/sign-file" sha256 "$out/certs/signing_key.pem" "$out/certs/signing_key.x509" "$file"
}

dest=$work/stage/lib/modules/$release/updates
test -s "$work/logs/modules.built"
: > "$work/vendor.list"
: > "$work/vendor.dirs"
while IFS='|' read -r name ko; do
    test -s "$ko"
    base=${ko##*/}
    file=$dest/$base
    test ! -e "$file"
    sign_vendor_module "$ko" "$file"
    echo "$base" >> "$work/vendor.list"
    echo "obj/$name" >> "$work/vendor.dirs"
done < "$work/logs/modules.built"

LC_ALL=C sort -u -o "$work/vendor.list" "$work/vendor.list"
verify_vendor_stage() {
    local stage_work=$1
    depmod -b "$stage_work/stage" -e -E "$out/Module.symvers" "$release" 2>"$stage_work/depmod.log"
    if [[ -s $stage_work/depmod.log ]]; then
        head -40 "$stage_work/depmod.log" >&2
        exit 1
    fi
    python3 -I scripts/verify_soc_7311.py "$stage_work"
}

verify_vendor_stage "$work"
python3 -I scripts/check_vendor_7311.py "$work" "$media_work"
# Keep the fixed vendor and audcam manifests intact. Verify a separate
# superset against the same GKI before exposing the extra signed modules.
if [[ $VARIANT == release ]]; then
    extra=$(mktemp -d "$work/oplus.XXXXXX")
    repo=${SCHED_SRC:-$PWD/src}/mods8750
    rev=$(awk '$1 == "src/mods8750" {print $3}' configs/sources.lock)
    [[ $rev =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid mods8750 pin" >&2; exit 1; }
    mkdir "$extra/src"
    git -C "$repo" archive "$rev:vendor/oplus/kernel" \
        network/oplus_vnet/oplus_vnet.c cpu/waker_identify/waker_identify.{c,h} \
        cpu/midas/v1_gki/{midas_dev.c,midas_dev.h,midas_ioctl.c,midas_module.c,binder_stats_dev.c} |
        tar -x -C "$extra/src"
    find "$extra/src" -type f -exec sed -i 's/\r$//' {} +
    patch -d "$extra/src" -p1 --batch --forward --fuzz=0 < scripts/vendor-oplus-7311.patch
    bash scripts/build_vendor_7311.sh --oplus "$extra"

    cp -a --reflink=auto "$work/stage" "$extra/stage"
    ln -s "$work/soc" "$extra/soc"
    ln -s "$work/media" "$extra/media"
    cp "$work/media.dirs" "$extra/media.dirs"
    sed 's|^|../|' "$work/vendor.dirs" > "$extra/vendor.dirs"
    echo obj >> "$extra/vendor.dirs"
    LC_ALL=C sort "$work/vendor.list" "$extra/oplus.list" > "$extra/vendor.list"
    updates=$extra/stage/lib/modules/$release/updates
    while read -r base; do
        file=$updates/$base
        test ! -e "$file"
        sign_vendor_module "$extra/obj/$base" "$file"
    done < "$extra/oplus.list"
    verify_vendor_stage "$extra"

    mkdir "$extra/signed"
    while read -r base; do
        case "$base" in
            oplus_network_vnet.ko) imports=(nf_register_net_hook neigh_xmit rtnl_link_register) ;;
            oplus_bsp_waker_identify.ko) imports=(__tracepoint_android_rvh_try_to_wake_up_success) ;;
            oplus_bsp_midas.ko) imports=(__tracepoint_android_vh_cpufreq_acct_update_power
                __tracepoint_android_vh_op13_binder_transaction __tracepoint_android_vh_op13_binder_new_ref
                __tracepoint_android_vh_op13_binder_del_ref) ;;
            *) echo "Unexpected Oplus module $base" >&2; exit 1 ;;
        esac
        modprobe --show-modversions "$updates/$base" | awk '{print $2}' > "$extra/$base.imports"
        for sym in "${imports[@]}"; do
            grep -Fxq "$sym" "$extra/$base.imports" || {
                echo "$base missing required import $sym" >&2
                exit 1
            }
        done
        cp "$updates/$base" "$extra/signed/"
    done < "$extra/oplus.list"
    ln -sfnT "${extra##*/}" "$work/oplus"
    echo "Verified Oplus vendor additions: $work/oplus/signed"
fi
echo "Verified vendor stage: $work/stage"
