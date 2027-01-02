#!/usr/bin/env python3
"""tp_op13_fix.py <techpack root>: techpack fixes of this port's own (sun's configuration builds code
the reference's kalama build did not), applied after scripts/tp_fix.py. Idempotent."""

import os
import re
import sys

# (file, old, new)
EDITS = [
    # FastRPC: the OnePlus 13's DT (sun) names its DSPs the old way -- label "adsp"/"cdsp", no
    # dsp-type, no instance-id -- and the SM8850 driver rejected every channel ("DSP label adsp
    # specified in DT is invalid", retried without end: test-46 flooded pstore, nothing reached
    # the DSPs). Those labels as the legacy domains the driver keeps for them: LPASS 0 = adsp,
    # NSP 0 = cdsp, NSP 1 = cdsp1, SDSP 0 = slpi, so user space keeps its domain ids.
    ("dsp-kernel/dsp/fastrpc.c",
     "\t/* Validate the label retrieved from DT */\n\tfor (int i = 1; i < FASTRPC_MAX_DSP_TYPE; i++) {\n",
     "\t/* op13: the OnePlus 13's DT labels (scripts/tp_op13_fix.py) */\n"
     "\tif (!of_property_present(rdev->of_node, \"dsp-type\")) {\n"
     "\t\tstatic const struct { const char *old, *label; u32 type, instance; } k618_legacy[] = {\n"
     "\t\t\t{ \"adsp\", \"lpass\", FASTRPC_LPASS, 0 }, { \"cdsp\", \"nsp\", FASTRPC_NSP, 0 },\n"
     "\t\t\t{ \"cdsp1\", \"nsp\", FASTRPC_NSP, 1 }, { \"sdsp\", \"sdsp\", FASTRPC_SDSP, 0 },\n"
     "\t\t\t{ \"slpi\", \"sdsp\", FASTRPC_SDSP, 0 },\n"
     "\t\t};\n\n"
     "\t\tfor (int i = 0; i < ARRAY_SIZE(k618_legacy); i++) {\n"
     "\t\t\tif (strcmp(label, k618_legacy[i].old))\n\t\t\t\tcontinue;\n"
     "\t\t\terr = fastrpc_add_domain_to_table(domain, k618_legacy[i].type,\n"
     "\t\t\t\t\tk618_legacy[i].label, k618_legacy[i].instance);\n"
     "\t\t\tif (err < 0)\n"
     "\t\t\t\tdev_err(rdev, \"Error %d: %s: failed to add legacy domain %s\\n\",\n"
     "\t\t\t\t\terr, __func__, label);\n"
     "\t\t\treturn err;\n\t\t}\n\t}\n\n"
     "\t/* Validate the label retrieved from DT */\n\tfor (int i = 1; i < FASTRPC_MAX_DSP_TYPE; i++) {\n"),
    # sun_perf_gpuconf has KGSL_USE_SHMEM: android_rvh_shmem_get_folio passes the folio order since
    # 6.12.18 -- in 6.18 too, not only up to 6.13
    ("graphics-kernel/kgsl_sharedmem.c",
     "#if ((KERNEL_VERSION(6, 12, 18) <= LINUX_VERSION_CODE) && \\\n"
     "\t(KERNEL_VERSION(6, 13, 0) > LINUX_VERSION_CODE))\n"
     "static void kgsl_shmem_fill_page(",
     "#if (KERNEL_VERSION(6, 12, 18) <= LINUX_VERSION_CODE)\n"
     "static void kgsl_shmem_fill_page("),
    # gpu_as_op13() takes the CLX table out (the phone's GMU firmware hung on it) but leaves the CLX
    # feature on: KGSL then WARNed every boot before turning CLX off (adreno_gen8_hfi.c:658,
    # test-70). The same outcome without the warning
    # kthread_create_worker() no longer starts its thread (6.13; scripts/vendor_fix618.py has the same
    # rule for the other drivers): KGSL's devfreq-notify and cooling workers sat unstarted in an
    # uninterruptible sleep until their first work, reported as hung every 2 minutes (test-70)
    ("graphics-kernel/kgsl_pwrscale.c",
     'kthread_create_worker(0, "kgsl_devfreq_notifier");',
     'kthread_run_worker(0, "kgsl_devfreq_notifier");\t/* op13: 6.13+ */'),
    ("graphics-kernel/kgsl_pwrctrl.c",
     'kthread_create_worker(0, "kgsl_cooling_worker");',
     'kthread_run_worker(0, "kgsl_cooling_worker");\t/* op13: 6.13+ */'),
    ("graphics-kernel/adreno_gen8_hfi.c",
     "\tif (WARN_ON(!gen8_core->clx_tbl)) {\n",
     "\tif (!gen8_core->clx_tbl) {\t/* op13: no CLX table (scripts/tp_op13_fix.py) */\n"),
    ("graphics-kernel/adreno_hfi.h",
     "\tu32 gmu_context_queue_addr;\n\tu32 dcvs_profile_addr;\n} __packed;",
     "\tu32 gmu_context_queue_addr;\n\t/* op13: no dcvs_profile_addr (SM8750 GMU firmware) */\n} __packed;"),
    ("graphics-kernel/adreno_gen8_hwsched_hfi.c",
     "\tcmd.version = 1;\n\tcmd.dcvs_profile_addr = GMU_BUF_ADDR(md);\n",
     "\t/* op13: version 0 and no dcvs_profile_addr, as the OnePlus 13's own KGSL sends it: version 1\n"
     "\t * announces the SM8850 layout with dcvs_profile_addr, which its GMU firmware does not have */\n"
     "\t(void)md;\n"),
]


def gpu_as_op13(root):
    """The OnePlus 13's GPU (Adreno 830: gen8_0_1, Sun v2's DT; gen8_0_0 for v1) as the OnePlus 13's
    own KGSL sets it up: without the GMU thermal mitigation, the thermal profile and the
    no-fault-tolerance timeout the SM8850 release sends its GMU (OnePlus took them out for SM8750:
    "bug:8274887"), and without the CLX table: OnePlus' SM8750 KGSL builds the same table in code,
    but here the GMU firmware answers it with error 115 every boot (test-40 and test-44 sent it and
    hung; test-43 left it out and its GPU came up). test-40: the phone's GMU firmware answered the boot handshake with HFI error 115
    (ResMgrCalibrate) and stopped acking, the GPU never came up, surfaceflinger kept dying."""
    path = os.path.join(root, "graphics-kernel/adreno-gpulist.h")
    if not os.path.exists(path):
        return 0
    text = open(path, encoding="utf-8", errors="surrogateescape").read()
    n = 0

    def fix(m):
        nonlocal n
        b = m.group(0)
        b2 = b.replace("ADRENO_ACD | ADRENO_CLX | ADRENO_GMU_THERMAL_MITIGATION,", "ADRENO_ACD | ADRENO_CLX,")
        b2 = re.sub(r"\n\t\.(cl_no_ft_timeout_ms|therm_profile|clx_tbl) =[^\n]*,", "", b2)
        if b2 != b:
            n += 1
        return b2
    text = re.sub(r"static const struct adreno_gen8_core adreno_gpu_core_gen8_0_[01] = \{.*?\n\};", fix, text,
                  flags=re.S)
    if n:
        open(path, "w", encoding="utf-8", errors="surrogateescape", newline="").write(text)
    return n


def main(argv):
    root = argv[1]
    n = gpu_as_op13(root)
    for rel, old, new in EDITS:
        path = os.path.join(root, rel)
        if not os.path.exists(path):
            continue
        text = open(path, encoding="utf-8", errors="surrogateescape").read()
        if new in text:
            continue
        if old in text:
            open(path, "w", encoding="utf-8", errors="surrogateescape", newline="").write(text.replace(old, new))
            n += 1
        else:
            print(f"tp_op13_fix: {rel}: text to change not found", file=sys.stderr)
            return 1
    print(f"tp_op13_fix: {n} changes")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
