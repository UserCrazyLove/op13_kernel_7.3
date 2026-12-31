#!/bin/bash
# build_ak3_7311.sh: package out/boot-test4/AnyKernel3-OP13-<REL>.zip from boot-full.img.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
VARIANT=${VARIANT:-test4}
B=$ROOT/out/boot-$VARIANT
FULL=$B/boot-full.img
AK=$ROOT/tools/AnyKernel3
AK64=$ROOT/tools/AnyKernel3-arm64

[ -f "$FULL" ] || { echo "build_ak3_7311: missing $FULL"; exit 1; }
ST=$B/ak3-stage
rm -rf "$ST" && mkdir -p "$ST/unpack" "$ST/zip/tools"
python3 "$ROOT/tools/mkbootimg/unpack_bootimg.py" --boot_img "$FULL" --out "$ST/unpack" > /dev/null
K=$ST/unpack/kernel
[ -s "$K" ] || { echo "build_ak3_7311: no kernel in $FULL"; exit 1; }
REL=$(grep -aom1 'Linux version 7\.3\.[^ ]*' "$K" | cut -d' ' -f3)
[ -n "$REL" ] || { echo "build_ak3_7311: $FULL's kernel is not a 7.3 kernel"; exit 1; }
OUT=$B/AnyKernel3-OP13-$REL.zip

Z=$ST/zip
cp -a "$AK/META-INF" "$AK/LICENSE" "$Z/"
cp "$AK/tools/ak3-core.sh" "$Z/tools/"
for t in busybox magiskboot magiskpolicy fec httools_static lptools_static snapshotupdater_static; do
    f=$AK64/$t
    [ -f "$f" ] || { echo "build_ak3_7311: missing arm64 $t"; exit 1; }
    [ "$(od -An -tx1 -N5 "$f" | tr -d ' \n')" = 7f454c4602 ] && [ "$(od -An -tx1 -j18 -N2 "$f" | tr -d ' \n')" = b700 ] \
        || { echo "build_ak3_7311: $t is not an arm64 binary"; exit 1; }
    cp "$f" "$Z/tools/$t"
done
chmod 755 "$Z/tools/"*
cp "$K" "$Z/Image"

cat > "$Z/anykernel.sh" <<EOF
### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers
## OnePlus 13 (SM8750 / PJZ110) - Linux $REL

properties() { '
kernel.string=OnePlus 13 - Linux $REL (ACK 7.3.11 bring-up)
do.devicecheck=0
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=OP5D0DL1
device.name2=CPH2653
device.name3=CPH2655
device.name4=CPH2649
device.name5=PJZ110
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; }

BLOCK=boot;
IS_SLOT_DEVICE=1;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

. tools/ak3-core.sh;

# Built-in do.devicecheck only inspects 4 props; verify OnePlus 13 across optional
# product props and mounted prop files (for Recovery), failing closed if unknown.
PROP_FILES="/odm/etc/build.prop /odm/build.prop /vendor/odm/etc/build.prop /vendor/build.prop /vendor/default.prop /product/etc/build.prop /product/build.prop /system_ext/etc/build.prop /system_ext/build.prop /system/build.prop /system_root/system/build.prop /system_root/default.prop /default.prop /prop.default";
PRODUCT_PROPS="ro.product.device ro.build.product ro.product.vendor.device ro.vendor.product.device ro.product.odm.device ro.product.system.device ro.product.system_ext.device ro.product.product.device ro.product.bootimage.device ro.product.model ro.product.vendor.model ro.vendor.product.model ro.product.odm.model ro.product.system.model ro.product.system_ext.model ro.product.product.model ro.product.bootimage.model ro.product.name ro.product.vendor.name ro.vendor.product.name ro.product.odm.name ro.product.system.name ro.product.system_ext.name ro.product.product.name ro.product.bootimage.name";

is_op13_id() {
    case "\$1" in
        OP5D0DL1|CPH2653|CPH2655|CPH2649|PJZ110) return 0 ;;
        *) return 1 ;;
    esac;
}

soc=\$(getprop ro.soc.model 2>/dev/null | tr -d '\r');
if [ -z "\$soc" ]; then
    for pf in \$PROP_FILES; do
        [ -f "\$pf" ] && [ -r "\$pf" ] || continue;
        soc=\$(file_getprop "\$pf" ro.soc.model 2>/dev/null | tr -d '\r');
        [ -n "\$soc" ] && break;
    done;
fi;
[ -z "\$soc" ] || [ "\$soc" = SM8750 ] || abort "This kernel is for the OnePlus 13 (SM8750), not \$soc. Aborting...";

matched_prop="";
matched_val="";
seen_props="";
seen_count=0;
for prop in \$PRODUCT_PROPS; do
    val=\$(getprop "\$prop" 2>/dev/null | tr -d '\r');
    [ -n "\$val" ] || continue;
    if is_op13_id "\$val"; then
        matched_prop="\$prop";
        matched_val="\$val";
        break;
    fi;
    if [ "\$seen_count" -lt 4 ]; then
        seen_props="\${seen_props:+\$seen_props, }\$prop=\$val";
        seen_count=\$((seen_count + 1));
    fi;
done;
if [ -z "\$matched_val" ]; then
    for pf in \$PROP_FILES; do
        [ -f "\$pf" ] && [ -r "\$pf" ] || continue;
        for prop in \$PRODUCT_PROPS; do
            val=\$(file_getprop "\$pf" "\$prop" 2>/dev/null | tr -d '\r');
            [ -n "\$val" ] || continue;
            if is_op13_id "\$val"; then
                matched_prop="\$prop@\$pf";
                matched_val="\$val";
                break 2;
            fi;
            if [ "\$seen_count" -lt 4 ]; then
                seen_props="\${seen_props:+\$seen_props, }\$prop=\$val";
                seen_count=\$((seen_count + 1));
            fi;
        done;
    done;
fi;
if [ -z "\$matched_val" ]; then
    if [ -n "\$seen_props" ]; then
        abort "Unsupported device (\$seen_props). This kernel is for OnePlus 13 (OP5D0DL1/CPH2653/CPH2655/CPH2649/PJZ110). Aborting...";
    else
        abort "Unable to identify device (missing product properties). This kernel is for OnePlus 13 (OP5D0DL1/CPH2653/CPH2655/CPH2649/PJZ110). Aborting...";
    fi;
fi;
ui_print "Verified OnePlus 13: \$matched_val (\$matched_prop)";

split_boot;
if ! grep -qE 'Linux version (6\.18|7\.3)\.' \$BOOTIMG 2>/dev/null; then
    for d in /sdcard/Download /data/media/0/Download; do
        if [ -d \$d ] && cp -f \$BOOTIMG \$d/boot-stock\$SLOT.img 2>/dev/null; then
            ui_print "Stock boot saved: \$d/boot-stock\$SLOT.img";
            break;
        fi;
    done;
fi;
if [ -f "\$SPLITIMG/header" ]; then
    hdr_changed=0;
    hdr_new="";
    while IFS= read -r hdr_line || [ -n "\$hdr_line" ]; do
        case "\$hdr_line" in
            cmdline=*)
                set -f;
                for hdr_tok in \${hdr_line#cmdline=}; do
                    if [ "\$hdr_tok" = "initcall_blacklist=qcom_geni_serial_init" ]; then
                        hdr_changed=1;
                    else
                        hdr_new="\${hdr_new:+\$hdr_new }\$hdr_tok";
                    fi;
                done;
                set +f;
                break;
                ;;
        esac;
    done < "\$SPLITIMG/header";
    if [ "\$hdr_changed" = 1 ]; then
        (while IFS= read -r hdr_line || [ -n "\$hdr_line" ]; do
            case "\$hdr_line" in
                cmdline=*) printf 'cmdline=%s\n' "\$hdr_new" || exit 1 ;;
                *) printf '%s\n' "\$hdr_line" || exit 1 ;;
            esac;
        done) < "\$SPLITIMG/header" > "\$SPLITIMG/header.tmp" &&
            mv -f "\$SPLITIMG/header.tmp" "\$SPLITIMG/header" ||
            { rm -f "\$SPLITIMG/header.tmp"; abort "Failed to update boot header. Aborting..."; };
        ui_print "Removed stale initcall_blacklist=qcom_geni_serial_init from boot header";
    fi;
fi;
flash_boot;
EOF

rm -f "$OUT"
(cd "$Z" && zip -r9 -q -X "$OUT" .)
echo "build_ak3_7311: OK -> $OUT ($(stat -c %s "$OUT") bytes, Linux $REL)"
