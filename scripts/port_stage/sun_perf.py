"""Evaluated sun_perf settings for the 7.3.11 patch base.

The old build ran Kconfig and dropped modules after compile/link failures.
Keep that selection explicit so staging needs neither a compiler nor old
build outputs. Derived from k618_soc_kbuild.py output (d46605817eb9).
"""

from pathlib import Path

# Vendor options missing from the 6.18 GKI. A trailing * marks switches
# forced on for the SoC pass only (including KGSL's separate governors).
OPTIONS = """
ARCH_SUN=y
ARM_QCOM_CPUFREQ_HW=m
ARM_QCOM_CPUFREQ_HW_DEBUG=m*
ARM_QCOM_CPUFREQ_THERMAL=m
ARM_SMMU=m
ARM_SMMU_DISABLE_BYPASS_BY_DEFAULT=y
ARM_SMMU_MMU_500_CPRE_ERRATA=y
ARM_SMMU_QCOM=m
CFG80211=m
CFG80211_REQUIRE_SIGNED_REGDB=y
CFG80211_USE_KERNEL_REGDB_KEYS=y
CHR_DEV_SG=m
COMMON_CLK_QCOM=m
CORESIGHT=m
CORESIGHT_CSR=m
CORESIGHT_CTI=m
CORESIGHT_DUMMY=m
CORESIGHT_LINKS_AND_SINKS=m
CORESIGHT_LINK_AND_SINK_TMC=m
CORESIGHT_QMI=m
CORESIGHT_REMOTE_ETM=m
CORESIGHT_STM=m
CORESIGHT_TGU=m
CORESIGHT_TPDA=m
CORESIGHT_TPDM=m
CORESIGHT_TRACE_NOC=m
CORESIGHT_UETM=m
CPU_IDLE_GOV_QCOM_LPM=m
CRYPTO_DEV_QCOM_RNG=m*
DEVFREQ_GOV_QCOM_ADRENO_TZ=m*
DEVFREQ_GOV_QCOM_GPUBW_MON=m*
DRM_LT9611UXC=m*
DRM_MSM_HELPER=m
EDAC_QCOM=m
GH_ARM64_DRV=m
GH_CTRL=m
GH_DBL=m
GH_IRQ_LEND=m
GH_MEM_NOTIFIER=m
GH_MSGQ=m
GH_PANIC_NOTIFIER=m
GH_PROXY_SCHED=m
GH_RM_BOOSTER=m
GH_RM_DRV=m
GH_SECURE_VM_LOADER=m
GH_TLMM_VM_MEM_ACCESS=m
GH_VIRT_WATCHDOG=m
GIC_INTERRUPT_ROUTING=m
GUNYAH=m
GUNYAH_DRIVERS=y
GUNYAH_HYPERCALLS=m
GUNYAH_IOEVENTFD=m
GUNYAH_IRQFD=m
GUNYAH_PLATFORM_HOOKS=m
GUNYAH_QCOM_TRUSTED_VM=m
GUNYAH_TIMER=m
HVC_GUNYAH=m
HWMON=m
HWSPINLOCK_QCOM=m
I2C_MSM_GENI=m
I3C_MASTER_MSM_GENI=m
INPUT_PM8941_PWRKEY=m
INPUT_QCOM_HV_HAPTICS=m
INPUT_QPNP_POWER_ON=m*
INTERCONNECT_CLK=m
INTERCONNECT_QCOM_BCM_VOTER=m
INTERCONNECT_QCOM_DEBUG=m
INTERCONNECT_QCOM_QOS=m
INTERCONNECT_QCOM_RPMH=m
INTERCONNECT_QCOM_RPMH_POSSIBLE=m
INTERCONNECT_QCOM_SUN=m
IOMMU_IO_PGTABLE_FAST=y
IPC_LOGGING=m
IPC_LOG_MINIDUMP_BUFFERS=16
LEDS_QCOM_FLASH=m*
LEDS_QCOM_LPG=m
LEDS_QPNP_VIBRATOR_LDO=m*
LEDS_QTI_FLASH=m
MAC80211=m
MAC80211_RC_DEFAULT=""
MEM_SHARE_QMI_SERVICE=m
MFD_I2C_PMIC=m
MFD_SPMI_PMIC=m
MHI_BUS=m
MHI_BUS_MISC=y
MHI_SATELLITE=m
MHI_UCI=m
MINIDUMP_MAX_ENTRIES=200
MMC_CQHCI=m
MMC_SDHCI_MSM=m
MSM_BOOT_STATS=m
MSM_GPI_DMA=m
MSM_HAB_DEFAULT_VMID=2
MSM_PERFORMANCE=m
MSM_QBT_HANDLER=m*
MSM_QMP=m
MSM_RDBG=m
MSM_SYSSTATS=m
MSM_SYSSTATS_STUB_NONEXPORTED_SYMBOLS=y
MSM_TMECOM_QMP=m*
NL80211_TESTMODE=y
NOP_USB_XCEIV=m
NVMEM_QCOM_QFPROM=m
NVMEM_SPMI_SDAM=m
OPLUS_FEATURE_GEAS=m
OPLUS_FEATURE_GEAS_FDRIVE=m
OPLUS_FEATURE_GEAS_MEMLAT=m
OPLUS_FEATURE_STANDBY_NETLINK_CLOCK=y
OPLUS_FEATURE_STANDBY_NETLINK_REGULATOR=y
OPLUS_FEATURE_STANDBY_NETLINK_SMP2P=y
OPLUS_POWERINFO_STANDBY_DEBUG=y
OPLUS_RPMH_QCOM=y
OPLUS_SCHED_GROUP_OPT=y
PCI_MSM=m
PDR_INDICATION_NOTIF_TIMEOUT=9000
PHY_QCOM_UFS=m
PHY_QCOM_UFS_QRBTC_SDM845=m
PHY_QCOM_UFS_V4_SUN=m
PINCTRL_MSM=m
PINCTRL_QCOM_SPMI_PMIC=m
PINCTRL_SUN=m
POWER_RESET_QCOM_DOWNLOAD_MODE=m
POWER_RESET_QCOM_DOWNLOAD_MODE_DEFAULT=y
POWER_RESET_QCOM_PON=m
POWER_RESET_QCOM_REBOOT_REASON=m
PWM_QTI_LPG=m*
Q2SPI_MSM_GENI=m
QCOM_ADSP_SLEEPMON=m
QCOM_AOSS_QMP=m
QCOM_BAM_DMA=m
QCOM_BWMON=m
QCOM_CDSP_RM=m
QCOM_CLK_RPMH=m
QCOM_COMMAND_DB=m
QCOM_CPUCP=m
QCOM_CPUCP_FAST=m
QCOM_CPUSS_SLEEP_STATS=m*
QCOM_CPUSS_SLEEP_STATS_V4=m*
QCOM_CPU_PHYS_LOG_MAP=m
QCOM_CPU_VENDOR_HOOKS=m
QCOM_CRM_V2=m
QCOM_DCC_V2=m
QCOM_DCVS=m
QCOM_DCVS_FP=m
QCOM_DEBUG_SYMBOL=m
QCOM_DMABUF_HEAPS=m
QCOM_DMABUF_HEAPS_CARVEOUT=y
QCOM_DMABUF_HEAPS_CMA=y
QCOM_DMABUF_HEAPS_DEFERRED_FREE=m
QCOM_DMABUF_HEAPS_PAGE_POOL_REFILL=y
QCOM_DMABUF_HEAPS_SYSTEM=y
QCOM_DMABUF_HEAPS_SYSTEM_SECURE=y
QCOM_DYNAMIC_RAMOOPS=m
QCOM_DYN_MINIDUMP_STACK=y
QCOM_EUD=m
QCOM_FORCE_WDOG_BITE_ON_PANIC=y
QCOM_FSA4480_I2C=m*
QCOM_GDSC_REGULATOR=m
QCOM_GLINK=m*
QCOM_GLINK_PKT=m
QCOM_HUNG_TASK_ENH=m
QCOM_INLINE_CRYPTO_ENGINE=m
QCOM_IOMMU_DEBUG=m
QCOM_IOMMU_UTIL=m
QCOM_IPCC=m
QCOM_IRQ_STAT=y
QCOM_LAZY_MAPPING=m
QCOM_LLCC=m
QCOM_LLCC_HEURISTICS=m*
QCOM_LLCC_PERFMON=m
QCOM_LLCC_PMU=m
QCOM_LOGBUF_BOOTLOG=m
QCOM_LOGBUF_VENDOR_HOOKS=m
QCOM_MDT_LOADER=m
QCOM_MEMLAT=m
QCOM_MEMORY_DUMP_V2=m
QCOM_MEM_BUF=m
QCOM_MEM_BUF_DEV=m
QCOM_MEM_BUF_DEV_GH=y
QCOM_MEM_BUF_GH=y
QCOM_MEM_BUF_MSGQ=m
QCOM_MEM_HOOKS=m*
QCOM_MEM_OFFLINE=m
QCOM_MINIDUMP=m
QCOM_MINIDUMP_FTRACE=y
QCOM_MINIDUMP_PANIC_CPUFREQ_INFO=y
QCOM_MINIDUMP_PANIC_CPU_CONTEXT=y
QCOM_MINIDUMP_PANIC_DUMP=y
QCOM_MINIDUMP_PANIC_KTASK_STACK=y
QCOM_MINIDUMP_PSTORE=y
QCOM_MINIDUMP_SMEM=y
QCOM_PANEL_EVENT_NOTIFIER=m
QCOM_PANIC_ON_NOTIF_TIMEOUT=y
QCOM_PANIC_ON_PDR_NOTIF_TIMEOUT=y
QCOM_PCIE_PDC=m
QCOM_PDC=m
QCOM_PD_MAPPER=m
QCOM_PIL_INFO=m
QCOM_PMU_LIB=m
QCOM_Q6V5_COMMON=m
QCOM_Q6V5_PAS=m
QCOM_Q6V5_PAS_SOCCP_V1=y
QCOM_QFPROM_SYS=m*
QCOM_RAMDUMP=m
QCOM_RPMH=m
QCOM_RPMH_TIMEOUT=5000
QCOM_RPROC_BOTH_DUMPS=y
QCOM_RPROC_COMMON=m
QCOM_SCM=m
QCOM_SECURE_BUFFER=m
QCOM_SHOW_RESUME_IRQ=m
QCOM_SI_CORE=m
QCOM_SI_CORE_MEM_OBJECT=m
QCOM_SI_CORE_WQ=y
QCOM_SMEM=m
QCOM_SMP2P=m
QCOM_SMP2P_SLEEPSTATE=m
QCOM_SOCINFO=m
QCOM_SPMI_ADC5_GEN3=m
QCOM_SPMI_TEMP_ALARM=m
QCOM_SPSS=m
QCOM_STATS=m
QCOM_SYSMON=m
QCOM_SYSMON_SUBSYSTEM_STATS=m
QCOM_TSENS=m
QCOM_TZMEM=m
QCOM_TZMEM_MODE_SHMBRIDGE=y
QCOM_VADC_COMMON=m
QCOM_VA_MINIDUMP=m
QCOM_VM_ALIVE_LOG_DUMPER=y
QCOM_VM_DMESG_DUMPER=m
QCOM_WATCHDOG_BARK_TIME=11000
QCOM_WATCHDOG_IPI_PING=y
QCOM_WATCHDOG_PET_TIME=9360
QCOM_WATCHDOG_WAKEUP_ENABLE=y
QCOM_WCD_USBSS_I2C=m
QCOM_WDT_CORE=m
QRTR=m
QRTR_GUNYAH=m
QRTR_MHI=m
QRTR_NODE_ID=y
QRTR_SMD=m
QRTR_TUN=m
QRTR_WAKEUP_MS=0
QSEECOM_PROXY=m
QSEE_IPC_IRQ_BRIDGE=m
QTEE_SHM_BRIDGE=y
QTI_ALTMODE_GLINK=m
QTI_BATTERY_CHARGER=m
QTI_BATTERY_GLINK_DEBUG=m
QTI_BCL_PMIC5=m
QTI_BCL_SOC_DRIVER=m
QTI_CHARGER_ULOG_GLINK=m
QTI_CPUCP_LOG=m
QTI_CPUFREQ_CDEV=m
QTI_CPU_HOTPLUG_COOLING_DEVICE=m
QTI_CPU_MPAM_INTERFACE=m
QTI_CPU_PAUSE_COOLING_DEVICE=m
QTI_DDR_COOLING_DEVICE=m
QTI_DEVFREQ_CDEV=m
QTI_DMOF_SCMI=m
QTI_GLINK_ADC=m
QTI_IOMMU_SUPPORT=m
QTI_MPAM=m
QTI_MPAM_MSC=m*
QTI_MPAM_MSC_SLC=m*
QTI_PLATFORM_MPAM_INTERFACE=m
QTI_PMIC_EUSB2_REPEATER=m
QTI_PMIC_GLINK=m
QTI_PMIC_GLINK_DEBUG=m
QTI_PMIC_PON_LOG=m
QTI_QCOM_SCMI_CLIENT=m
QTI_QMI_COOLING_DEVICE=m
QTI_QMI_SENSOR_V2=m
QTI_SCMI_VENDOR_PROTOCOL=m
QTI_SLC_MPAM_INTERFACE=m*
QTI_SYS_PM_VX=m
QTI_THERMALZONE_CONFIG_DEBUG=m
QTI_THERMAL_VENDOR_HOOK=m
QTI_USERSPACE_CDEV=m
REBOOT_MODE=m
REGMAP_QTI_DEBUGFS=m
REGULATOR_DEBUG_CONTROL=m
REGULATOR_PROXY_CONSUMER=m
REGULATOR_QCOM_AMOLED=m
REGULATOR_QCOM_PM8008=m*
REGULATOR_QTI_FIXED_VOLTAGE=m
REGULATOR_QTI_OCP_NOTIFIER=m
REGULATOR_RPMH=m
REGULATOR_STUB=m
RPMSG_QCOM_GLINK=m
RPMSG_QCOM_GLINK_SMEM=m
RPMSG_QCOM_GLINK_SPSS=m
RPMSG_QCOM_SMD=m
RPROC_SSR_NOTIF_TIMEOUT=20000
RPROC_SYSMON_NOTIF_TIMEOUT=20000
RPROC_SYSMON_SHUTDOWN_NOTIF_TIMEOUT=10000
RTC_DRV_PM8XXX=m
SCSI_UFS_CRYPTO_QTI=m
SCSI_UFS_QCOM=m
SENSORS_QTI_AMOLED_ECM=m
SERIAL_MSM_GENI=m
SHOW_SUSPEND_EPOCH=m*
SLIMBUS=m
SLIM_QCOM_NGD_CTRL=m
SM_CAMBISTMCLKCC_SUN=m
SM_CAMCC_SUN=m
SM_DEBUGCC_SUN=m
SM_DISPCC_SUN=m
SM_EVACC_SUN=m
SM_GCC_SUN=m
SM_GPUCC_SUN=m
SM_TCSRCC_SUN=m
SM_VIDEOCC_SUN=m
SND_USB_AUDIO_QMI=m*
SPI_MSM_GENI=m
SPMI_MSM_PMIC_ARB=m
SPMI_MSM_PMIC_ARB_DEBUG=m
SPS=m
SPS_SUPPORT_NDP_BAM=y
STM=m
STM_PROTO_OST=m
STM_SOURCE_CONSOLE=m
STM_SOURCE_FTRACE=m
STM_SOURCE_HEARTBEAT=m
UCSI_QTI_GLINK=m
UIO_MSM_SHAREDMEM=m
USB_CONFIGFS_F_CCID=m
USB_CONFIGFS_F_CDEV=m
USB_CONFIGFS_F_GSI=m
USB_CONFIGFS_F_QDSS=m
USB_DWC3_MSM=m
USB_F_CCID=m
USB_F_CDEV=m
USB_F_FS_IPC_LOGGING=m
USB_F_GSI=m
USB_F_QDSS=m
USB_M31_MSM_EUSB2_PHY=m
USB_MSM_EUSB2_PHY=m*
USB_MSM_SSPHY_QMP=m
USB_QCOM_EMU_PHY=m
USB_REDRIVER=m
USB_REDRIVER_NB7VPQ904M=m
USB_REPEATER=m
ZRAM=m
ZRAM_BACKEND_FORCE_LZO=y
ZRAM_BACKEND_LZO=y
ZRAM_DEF_COMP="lzo-rle"
ZRAM_DEF_COMP_LZORLE=y
ZSMALLOC=m
"""

HEADER = """/* generated by kernel-6.18/k618_soc_kbuild.py: the evaluated vendor options the kernel's
 * own autoconf.h does not have */
"""


def configuration(root, soc=False, techpacks=False):
    settings = [opt.rstrip("*") for opt in OPTIONS.split() if soc or not opt.endswith("*")]
    if not soc:
        features = root / "device/op13/oplus-features.config"
        for line in features.read_text().splitlines():
            if line.startswith("CONFIG_") and not (techpacks and line.startswith("CONFIG_OPLUS_FEATURE_MM_OSVELTE=")):
                settings.append(line[7:])
    return "".join(f"CONFIG_{opt}\n" for opt in settings)


def autoconf(settings):
    lines = [HEADER]
    for option in settings.splitlines():
        key, value = option.split("=", 1)
        if value == "m":
            key += "_MODULE"
        if value in ("m", "y"):
            value = "1"
        lines.append(f"#ifndef {key}\n#define {key} {value}\n#endif\n")
    return "".join(lines)


KBUILD = """# generated by kernel-6.18/k618_soc_kbuild.py -- do not edit
ccflags-y += -include $(M)/gen/autoconf_vendor.h
# the vendor's headers before the kernel's own (as Kleaf's DDK has them): where both have a
# header of the same name, the vendor code was written against the vendor's
NOSTDINC_FLAGS += -I$(M)/include -I$(M)/include/uapi -I$(M)/arch/arm64/include
# kernel-internal headers by their path in the kernel tree ("drivers/clk/clk.h"), as DDK allows
ccflags-y += -I$(srctree)
# the GKI builds with W=1's prototype warnings and -Werror: vendor code is not held to them
ccflags-y += -Wno-error -Wno-missing-prototypes -Wno-missing-declarations

"""

# Include directories relative to the SoC tree and per-module defines.
FLAGS = (
    "arch/arm64/gunyah",  # 0
    "",  # 1
    "drivers/bus/mhi drivers/bus/mhi/host drivers/remoteproc drivers/rpmsg kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/pinctrl/qcom drivers/clk/qcom",  # 2
    "drivers/clk/qcom drivers/soc/qcom kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 3
    "drivers/clk/qcom",  # 4
    "drivers/cpuidle/governors",  # 5
    "include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 6
    "drivers/dma-buf/heaps",  # 7
    "drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf drivers/soc/qcom include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 8
    "drivers/dma/qcom kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 9
    "drivers/firmware/qcom/si_core include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/soc/qcom/mem_buf drivers/dma-buf/heaps drivers/soc/qcom",  # 10
    "drivers/firmware/qcom/si_core include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 11
    "drivers/hwtracing/coresight",  # 12
    "drivers/hwtracing/coresight drivers/hwtracing/stm -D__DISABLE_TRACE_MMIO__",  # 13
    "drivers/hwtracing/coresight drivers/usb/gadget/function drivers/usb/dwc3 drivers/soc/qcom drivers/remoteproc drivers/rpmsg kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/clk/qcom drivers/iommu",  # 14
    "drivers/hwtracing/coresight include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 15
    "drivers/hwtracing/stm",  # 16
    "drivers/i2c/busses drivers/dma/qcom kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 17
    "drivers/i3c/master drivers/dma/qcom kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/pinctrl/qcom",  # 18
    "kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 19
    "drivers/remoteproc drivers/soc/qcom drivers/rpmsg kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 20
    "drivers/interconnect/qcom drivers/soc/qcom kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 21
    "drivers/interconnect/qcom",  # 22
    "drivers/iommu/arm/arm-smmu drivers/iommu include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 23
    "drivers/iommu",  # 24
    "drivers/iommu include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 25
    "drivers/soc/qcom kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 26
    "drivers/mmc/host include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 27
    "drivers/mmc/host include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/pinctrl/qcom drivers/clk/qcom drivers/soc/qcom kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf",  # 28
    "drivers/remoteproc drivers/rpmsg kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/pinctrl/qcom drivers/clk/qcom",  # 29
    "drivers/phy/qualcomm",  # 30
    "drivers/pinctrl/qcom include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 31
    "drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 32
    "-DQTI_FIXED_REGULATOR",  # 33
    "drivers/remoteproc",  # 34
    "drivers/remoteproc drivers/rpmsg kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 35
    "drivers/remoteproc include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/rpmsg kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf",  # 36
    "drivers/rpmsg kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 37
    "drivers/slimbus drivers/remoteproc drivers/soc/qcom drivers/rpmsg kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 38
    "drivers/slimbus",  # 39
    "drivers/soc/qcom",  # 40
    "drivers/soc/qcom/dcvs drivers/soc/qcom kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 41
    "drivers/soc/qcom drivers/virt/gunyah include/linux drivers/firmware/qcom arch/arm64/gunyah drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf",  # 42
    "drivers/virt/gunyah arch/arm64/gunyah include/linux drivers/firmware/qcom drivers/soc/qcom drivers/pinctrl/qcom",  # 43
    "drivers/soc/qcom include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 44
    "drivers/rpmsg kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/remoteproc",  # 45
    "drivers/soc/qcom/mem_buf drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 46
    "drivers/soc/qcom/mem_buf drivers/dma-buf/heaps drivers/soc/qcom include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 47
    "drivers/soc/qcom/memshare",  # 48
    "drivers/soc/qcom/memshare drivers/remoteproc drivers/rpmsg kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 49
    "drivers/soc/qcom/mpam",  # 50
    "drivers/soc/qcom/sps kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 51
    "drivers/soc/qcom/tmecom",  # 52
    "drivers/soc/qcom drivers/remoteproc drivers/rpmsg kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 53
    "drivers/spi drivers/dma/qcom kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 54
    "drivers/spi kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 55
    "drivers/thermal/qcom kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 56
    "drivers/thermal/qcom",  # 57
    "drivers/virt/gunyah include/linux drivers/firmware/qcom arch/arm64/gunyah drivers/soc/qcom",  # 58
    "drivers/tty/serial kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 59
    "drivers/ufs/host include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/phy/qualcomm drivers/clk/qcom drivers/soc/qcom kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf",  # 60
    "drivers/ufs/host include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 61
    "drivers/usb/dwc3 drivers/soc/qcom drivers/remoteproc drivers/rpmsg kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/clk/qcom",  # 62
    "drivers/usb/gadget/function",  # 63
    "drivers/usb/gadget/function drivers/usb/dwc3 drivers/soc/qcom drivers/remoteproc drivers/rpmsg kernel/trace drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/clk/qcom",  # 64
    "drivers/usb/phy",  # 65
    "drivers/virt/gunyah",  # 66
    "drivers/virt/gunyah arch/arm64/gunyah",  # 67
    "net/mac80211 net/wireless",  # 68
    "net/qrtr kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 69
    "net/qrtr kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/bus/mhi drivers/bus/mhi/host drivers/remoteproc drivers/rpmsg drivers/pinctrl/qcom drivers/clk/qcom",  # 70
    "net/qrtr kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah drivers/rpmsg",  # 71
    "net/wireless",  # 72
    "sound/usb kernel/trace drivers/soc/qcom drivers/dma-buf/heaps drivers/dma-buf/heaps/aizerofs drivers/soc/qcom/mem_buf include/linux drivers/firmware/qcom drivers/virt/gunyah arch/arm64/gunyah",  # 73
)

# Output module, flags index, and ordered object paths.
MODULES = (
    ("gh_arm_drv", 0, "arch/arm64/gunyah/gh_arm.o arch/arm64/gunyah/irq.o arch/arm64/gunyah/reset.o"),
    ("qti-regmap-debugfs", 1, "drivers/base/regmap/qti-regmap-debugfs.o"),
    ("mhi_dev_satellite", 2, "drivers/bus/mhi/devices/mhi_satellite.o"),
    ("mhi_dev_uci", 2, "drivers/bus/mhi/devices/mhi_uci.o"),
    ("mhi", 2, "drivers/bus/mhi/host/boot.o drivers/bus/mhi/host/init.o drivers/bus/mhi/host/main.o drivers/bus/mhi/host/pm.o drivers/bus/mhi/host/misc.o"),
    ("rdbg", 1, "drivers/char/rdbg.o"),
    ("cambistmclkcc-sun", 3, "drivers/clk/qcom/cambistmclkcc-sun.o"),
    ("camcc-sun", 3, "drivers/clk/qcom/camcc-sun.o"),
    ("clk-dummy", 3, "drivers/clk/qcom/clk-dummy.o"),
    ("clk-qcom", 3, "drivers/clk/qcom/clk-alpha-pll.o drivers/clk/qcom/clk-branch.o drivers/clk/qcom/clk-debug.o drivers/clk/qcom/clk-hfpll.o drivers/clk/qcom/clk-opp.o drivers/clk/qcom/clk-pll.o drivers/clk/qcom/clk-pm.o drivers/clk/qcom/clk-rcg.o drivers/clk/qcom/clk-rcg2.o drivers/clk/qcom/clk-regmap-divider.o drivers/clk/qcom/clk-regmap-mux-div.o drivers/clk/qcom/clk-regmap-mux.o drivers/clk/qcom/clk-regmap-phy-mux.o drivers/clk/qcom/clk-regmap.o drivers/clk/qcom/common.o drivers/clk/qcom/reset.o drivers/clk/qcom/vdd-class.o drivers/clk/qcom/gdsc.o drivers/clk/qcom/gdsc-debug.o"),
    ("clk-rpmh", 3, "drivers/clk/qcom/clk-rpmh.o"),
    ("debugcc-sun", 3, "drivers/clk/qcom/debugcc-sun.o"),
    ("dispcc-sun", 3, "drivers/clk/qcom/dispcc-sun.o"),
    ("evacc-sun", 3, "drivers/clk/qcom/evacc-sun.o"),
    ("gcc-sun", 3, "drivers/clk/qcom/gcc-sun.o"),
    ("gdsc-regulator", 4, "drivers/clk/qcom/gdsc-regulator.o"),
    ("gpucc-sun", 3, "drivers/clk/qcom/gpucc-sun.o"),
    ("tcsrcc-sun", 3, "drivers/clk/qcom/tcsrcc-sun.o"),
    ("videocc-sun", 3, "drivers/clk/qcom/videocc-sun.o"),
    ("qcom-cpufreq-hw", 1, "drivers/cpufreq/qcom-cpufreq-hw.o"),
    ("qcom-cpufreq-hw-debug", 1, "drivers/cpufreq/qcom-cpufreq-hw-debug.o"),
    ("qcom-cpufreq-thermal", 1, "drivers/cpufreq/qcom-cpufreq-thermal.o"),
    ("qcom_lpm", 5, "drivers/cpuidle/governors/qcom-cluster-lpm.o drivers/cpuidle/governors/qcom-lpm-sysfs.o drivers/cpuidle/governors/qcom-lpm.o"),
    ("qcom-rng", 1, "drivers/crypto/qcom-rng.o"),
    ("governor_gpubw_mon", 1, "drivers/devfreq/governor_gpubw_mon.o"),
    ("governor_msm_adreno_tz", 6, "drivers/devfreq/governor_msm_adreno_tz.o"),
    ("deferred-free-helper", 7, "drivers/dma-buf/heaps/deferred-free-helper.o"),
    ("qcom_dma_heaps", 8, "drivers/dma-buf/heaps/qcom_dma_heap.o drivers/dma-buf/heaps/qcom_dt_parser.o drivers/dma-buf/heaps/qcom_sg_ops.o drivers/dma-buf/heaps/qcom_system_heap.o drivers/dma-buf/heaps/qcom_dynamic_page_pool.o drivers/dma-buf/heaps/qcom_secure_system_heap.o drivers/dma-buf/heaps/qcom_dynamic_page_pool.o drivers/dma-buf/heaps/qcom_dma_heap_secure_utils.o drivers/dma-buf/heaps/qcom_cma_heap.o drivers/dma-buf/heaps/qcom_carveout_heap.o drivers/dma-buf/heaps/qcom_dma_heap_secure_utils.o"),
    ("bam_dma", 9, "drivers/dma/qcom/bam_dma.o"),
    ("msm_gpi", 9, "drivers/dma/qcom/msm_gpi.o"),
    ("qcom_edac", 1, "drivers/edac/qcom_edac.o"),
    ("qcom_scmi_vendor", 1, "drivers/firmware/arm_scmi/qcom_scmi_vendor.o"),
    ("qcom-scm", 6, "drivers/firmware/qcom/qcom_scm-legacy.o drivers/firmware/qcom/qcom_scm-smc.o drivers/firmware/qcom/qcom_scm.o drivers/firmware/qcom/qcom_tzmem.o drivers/firmware/qcom/qtee_shmbridge.o"),
    ("mem_object", 10, "drivers/firmware/qcom/si_core/xts/mem-object.o"),
    ("si_core_module", 11, "drivers/firmware/qcom/si_core/qcom_scm_invoke.o drivers/firmware/qcom/si_core/si_core.o drivers/firmware/qcom/si_core/si_core_adci.o drivers/firmware/qcom/si_core/si_core_async.o drivers/firmware/qcom/si_core/si_core_helpers.o drivers/firmware/qcom/si_core/si_core_wq.o"),
    ("lt9611uxc", 1, "drivers/gpu/drm/bridge/lt9611uxc.o"),
    ("hwmon", 1, "drivers/hwmon/hwmon.o"),
    ("qti_amoled_ecm", 1, "drivers/hwmon/qti_amoled_ecm.o"),
    ("qcom_hwspinlock", 1, "drivers/hwspinlock/qcom_hwspinlock.o"),
    ("coresight", 12, "drivers/hwtracing/coresight/coresight-cfg-afdo.o drivers/hwtracing/coresight/coresight-cfg-preload.o drivers/hwtracing/coresight/coresight-config.o drivers/hwtracing/coresight/coresight-core.o drivers/hwtracing/coresight/coresight-etm-perf.o drivers/hwtracing/coresight/coresight-platform.o drivers/hwtracing/coresight/coresight-syscfg-configfs.o drivers/hwtracing/coresight/coresight-syscfg.o drivers/hwtracing/coresight/coresight-sysfs.o drivers/hwtracing/coresight/coresight-trace-id.o"),
    ("coresight-csr", 12, "drivers/hwtracing/coresight/coresight-csr.o"),
    ("coresight-cti", 12, "drivers/hwtracing/coresight/coresight-cti-core.o drivers/hwtracing/coresight/coresight-cti-platform.o drivers/hwtracing/coresight/coresight-cti-sysfs.o"),
    ("coresight-dummy", 12, "drivers/hwtracing/coresight/coresight-dummy.o"),
    ("coresight-funnel", 12, "drivers/hwtracing/coresight/coresight-funnel.o"),
    ("coresight-qmi", 12, "drivers/hwtracing/coresight/coresight-qmi.o"),
    ("coresight-remote-etm", 12, "drivers/hwtracing/coresight/coresight-remote-etm.o"),
    ("coresight-replicator", 12, "drivers/hwtracing/coresight/coresight-replicator.o"),
    ("coresight-stm", 13, "drivers/hwtracing/coresight/coresight-stm.o"),
    ("coresight-tgu", 12, "drivers/hwtracing/coresight/coresight-tgu.o"),
    ("coresight-tmc", 14, "drivers/hwtracing/coresight/coresight-byte-cntr.o drivers/hwtracing/coresight/coresight-tmc-core.o drivers/hwtracing/coresight/coresight-tmc-etf.o drivers/hwtracing/coresight/coresight-tmc-etr.o drivers/hwtracing/coresight/coresight-tmc-usb.o"),
    ("coresight-tmc-sec", 15, "drivers/hwtracing/coresight/coresight-tmc-sec.o"),
    ("coresight-tpda", 12, "drivers/hwtracing/coresight/coresight-tpda.o"),
    ("coresight-tpdm", 15, "drivers/hwtracing/coresight/coresight-tpdm.o"),
    ("coresight-trace-noc", 12, "drivers/hwtracing/coresight/coresight-trace-noc.o"),
    ("coresight-uetm", 12, "drivers/hwtracing/coresight/coresight-uetm.o"),
    ("stm_console", 16, "drivers/hwtracing/stm/console.o"),
    ("stm_core", 16, "drivers/hwtracing/stm/core.o drivers/hwtracing/stm/policy.o"),
    ("stm_ftrace", 16, "drivers/hwtracing/stm/ftrace.o"),
    ("stm_heartbeat", 16, "drivers/hwtracing/stm/heartbeat.o"),
    ("stm_p_ost", 16, "drivers/hwtracing/stm/p_ost.o"),
    ("i2c-msm-geni", 17, "drivers/i2c/busses/i2c-msm-geni.o"),
    ("i3c-master-msm-geni", 18, "drivers/i3c/master/i3c-master-msm-geni.o"),
    ("qcom-spmi-adc5-gen3", 19, "drivers/iio/adc/qcom-spmi-adc5-gen3.o"),
    ("qcom-vadc-common", 1, "drivers/iio/adc/qcom-vadc-common.o"),
    ("qti-glink-adc", 20, "drivers/iio/adc/qti-glink-adc.o"),
    ("pm8941-pwrkey", 1, "drivers/input/misc/pm8941-pwrkey.o"),
    ("qpnp-power-on", 1, "drivers/input/misc/qpnp-power-on.o"),
    ("icc-clk", 1, "drivers/interconnect/icc-clk.o"),
    ("icc-bcm-voter", 21, "drivers/interconnect/qcom/bcm-voter.o"),
    ("icc-debug", 1, "drivers/interconnect/qcom/icc-debug.o"),
    ("icc-rpmh", 21, "drivers/interconnect/qcom/icc-rpmh.o"),
    ("qnoc-qos", 22, "drivers/interconnect/qcom/qnoc-qos.o"),
    ("qnoc-sun", 21, "drivers/interconnect/qcom/sun.o"),
    ("arm_smmu", 23, "drivers/iommu/arm/arm-smmu/arm-smmu-impl.o drivers/iommu/arm/arm-smmu/arm-smmu-nvidia.o drivers/iommu/arm/arm-smmu/arm-smmu.o drivers/iommu/arm/arm-smmu/arm-smmu-qcom.o drivers/iommu/arm/arm-smmu/arm-smmu-qcom-pm.o"),
    ("iommu-logger", 24, "drivers/iommu/iommu-logger.o"),
    ("msm_dma_iommu_mapping", 1, "drivers/iommu/msm_dma_iommu_mapping.o"),
    ("qcom_iommu_debug", 25, "drivers/iommu/qcom-iommu-debug-user.o drivers/iommu/qcom-iommu-debug.o"),
    ("qcom_iommu_util", 25, "drivers/iommu/qcom-iommu-util.o drivers/iommu/qcom-dma-iommu-generic.o drivers/iommu/io-pgtable-fast.o drivers/iommu/dma-mapping-fast.o drivers/iommu/qcom-io-pgtable-arm.o drivers/iommu/qcom-io-pgtable-alloc.o"),
    ("msm_show_resume_irq", 1, "drivers/irqchip/msm_show_resume_irq.o"),
    ("qcom-pdc", 19, "drivers/irqchip/qcom-pdc.o"),
    ("leds-qpnp-vibrator-ldo", 1, "drivers/leds/leds-qpnp-vibrator-ldo.o"),
    ("leds-qcom-lpg", 1, "drivers/leds/rgb/leds-qcom-lpg.o"),
    ("msm_qmp", 26, "drivers/mailbox/msm_qmp.o"),
    ("qcom-ipcc", 1, "drivers/mailbox/qcom-ipcc.o"),
    ("qcom-i2c-pmic", 1, "drivers/mfd/qcom-i2c-pmic.o"),
    ("qcom-spmi-pmic", 1, "drivers/mfd/qcom-spmi-pmic.o"),
    ("qseecom_proxy", 1, "drivers/misc/qseecom_proxy.o"),
    ("cqhci", 27, "drivers/mmc/host/cqhci-core.o drivers/mmc/host/cqhci-crypto.o"),
    ("sdhci-msm", 28, "drivers/mmc/host/sdhci-msm.o"),
    ("nvmem_qcom-spmi-sdam", 1, "drivers/nvmem/qcom-spmi-sdam.o"),
    ("nvmem_qfprom", 1, "drivers/nvmem/qfprom.o"),
    ("pci-msm-drv", 29, "drivers/pci/controller/pci-msm-msi.o drivers/pci/controller/pci-msm.o"),
    ("qcom_llcc_pmu", 1, "drivers/perf/qcom_llcc_pmu.o"),
    ("phy-qcom-ufs", 30, "drivers/phy/qualcomm/phy-qcom-ufs.o"),
    ("phy-qcom-ufs-qmp-v4-sun", 30, "drivers/phy/qualcomm/phy-qcom-ufs-qmp-v4-sun.o"),
    ("phy-qcom-ufs-qrbtc-sdm845", 30, "drivers/phy/qualcomm/phy-qcom-ufs-qrbtc-sdm845.o"),
    ("pinctrl-msm", 31, "drivers/pinctrl/qcom/pinctrl-msm.o"),
    ("pinctrl-spmi-gpio", 1, "drivers/pinctrl/qcom/pinctrl-spmi-gpio.o"),
    ("pinctrl-spmi-mpp", 1, "drivers/pinctrl/qcom/pinctrl-spmi-mpp.o"),
    ("pinctrl-sun", 31, "drivers/pinctrl/qcom/pinctrl-sun.o"),
    ("qcom-dload-mode", 32, "drivers/power/reset/qcom-dload-mode.o"),
    ("qcom-pon", 1, "drivers/power/reset/qcom-pon.o"),
    ("qcom-reboot-reason", 1, "drivers/power/reset/qcom-reboot-reason.o"),
    ("reboot-mode", 1, "drivers/power/reset/reboot-mode.o"),
    ("pwm-qti-lpg", 1, "drivers/pwm/pwm-qti-lpg.o"),
    ("debug-regulator", 1, "drivers/regulator/debug-regulator.o"),
    ("proxy-consumer", 1, "drivers/regulator/proxy-consumer.o"),
    ("qcom-amoled-regulator", 1, "drivers/regulator/qcom-amoled-regulator.o"),
    ("qcom-pm8008-regulator", 1, "drivers/regulator/qcom-pm8008-regulator.o"),
    ("qcom_pm8008-regulator", 1, "drivers/regulator/qcom_pm8008-regulator.o"),
    ("qti-fixed-regulator", 33, "drivers/regulator/qti_fixed_regulator.o"),
    ("qti-ocp-notifier", 19, "drivers/regulator/qti-ocp-notifier.o"),
    ("rpmh-regulator", 26, "drivers/regulator/rpmh-regulator.o"),
    ("stub-regulator", 1, "drivers/regulator/stub-regulator.o"),
    ("qcom_pil_info", 34, "drivers/remoteproc/qcom_pil_info.o"),
    ("qcom_q6v5", 35, "drivers/remoteproc/qcom_q6v5.o"),
    ("qcom_q6v5_pas", 36, "drivers/remoteproc/qcom_q6v5_pas.o"),
    ("qcom_spss", 36, "drivers/remoteproc/qcom_spss.o"),
    ("qcom_sysmon", 35, "drivers/remoteproc/qcom_sysmon.o"),
    ("rproc_qcom_common", 35, "drivers/remoteproc/qcom_common.o drivers/remoteproc/qcom_tracepoints.o"),
    ("glink_pkt", 37, "drivers/rpmsg/glink_pkt.o"),
    ("qcom_glink", 37, "drivers/rpmsg/qcom_glink_memshare.o drivers/rpmsg/qcom_glink_native.o drivers/rpmsg/qcom_glink_ssr.o"),
    ("qcom_glink_smem", 37, "drivers/rpmsg/qcom_glink_smem.o"),
    ("qcom_glink_spss", 37, "drivers/rpmsg/qcom_glink_spss.o"),
    ("qcom_smd", 1, "drivers/rpmsg/qcom_smd.o"),
    ("rtc-pm8xxx", 1, "drivers/rtc/rtc-pm8xxx.o"),
    ("sg", 1, "drivers/scsi/sg.o"),
    ("slim-qcom-ngd-ctrl", 38, "drivers/slimbus/qcom-ngd-ctrl.o"),
    ("slimbus", 39, "drivers/slimbus/core.o drivers/slimbus/messaging.o drivers/slimbus/sched.o drivers/slimbus/stream.o"),
    ("adsp_sleepmon", 36, "drivers/soc/qcom/adsp_sleepmon.o"),
    ("altmode-glink", 20, "drivers/soc/qcom/altmode-glink.o"),
    ("boot_stats", 1, "drivers/soc/qcom/boot_stats.o"),
    ("cdsprm", 1, "drivers/soc/qcom/cdsprm.o"),
    ("charger-ulog-glink", 20, "drivers/soc/qcom/charger-ulog-glink.o"),
    ("cmd-db", 1, "drivers/soc/qcom/cmd-db.o"),
    ("cpu_phys_log_map", 1, "drivers/soc/qcom/cpu_phys_log_map.o"),
    ("cpucp_fast", 1, "drivers/soc/qcom/cpucp_fast.o"),
    ("cpucp_log", 40, "drivers/soc/qcom/cpucp_log.o"),
    ("crm-v2", 26, "drivers/soc/qcom/crm-v2.o"),
    ("dcc_v2", 32, "drivers/soc/qcom/dcc_v2.o"),
    ("bwmon", 41, "drivers/soc/qcom/dcvs/bwmon.o"),
    ("dcvs_fp", 41, "drivers/soc/qcom/dcvs/dcvs_fp.o"),
    ("memlat", 41, "drivers/soc/qcom/dcvs/memlat.o"),
    ("qcom-dcvs", 41, "drivers/soc/qcom/dcvs/dcvs.o drivers/soc/qcom/dcvs/dcvs_epss.o drivers/soc/qcom/dcvs/dcvs_icc.o drivers/soc/qcom/dcvs/trace-dcvs.o"),
    ("qcom-pmu-lib", 1, "drivers/soc/qcom/dcvs/pmu_lib.o"),
    ("qcom_scmi_client", 1, "drivers/soc/qcom/dcvs/qcom_scmi_client.o"),
    ("debug_symbol", 40, "drivers/soc/qcom/debug_symbol.o"),
    ("dmesg_dumper", 42, "drivers/soc/qcom/dmesg_dumper.o"),
    ("eud", 6, "drivers/soc/qcom/eud.o"),
    ("fsa4480_i2c", 20, "drivers/soc/qcom/fsa4480-i2c.o"),
    ("gh_tlmm_vm_mem_access", 43, "drivers/soc/qcom/gh_tlmm_vm_mem_access.o"),
    ("gic_intr_routing", 44, "drivers/soc/qcom/gic_intr_routing.o"),
    ("glink_probe", 45, "drivers/soc/qcom/glink_probe.o"),
    ("llcc-qcom", 1, "drivers/soc/qcom/llcc-qcom.o"),
    ("llcc_heuristics", 1, "drivers/soc/qcom/llcc_heuristics.o"),
    ("llcc_perfmon", 40, "drivers/soc/qcom/llcc_perfmon.o"),
    ("mdt_loader", 6, "drivers/soc/qcom/mdt_loader.o"),
    ("mem-hooks", 1, "drivers/soc/qcom/mem-hooks.o"),
    ("mem-offline", 26, "drivers/soc/qcom/mem-offline.o"),
    ("mem_buf", 46, "drivers/soc/qcom/mem_buf/mem-buf.o drivers/soc/qcom/mem_buf/mem-buf-gh.o"),
    ("mem_buf_dev", 47, "drivers/soc/qcom/mem_buf/mem-buf-dev.o drivers/soc/qcom/mem_buf/mem-buf-ids.o drivers/soc/qcom/mem_buf/mem_buf_dma_buf.o drivers/soc/qcom/mem_buf/mem-buf-dev-gh.o"),
    ("mem_buf_msgq", 47, "drivers/soc/qcom/mem_buf/mem-buf-msgq.o"),
    ("memory_dump_v2", 32, "drivers/soc/qcom/memory_dump_v2.o"),
    ("heap_mem_ext_v01", 48, "drivers/soc/qcom/memshare/heap_mem_ext_v01.o"),
    ("msm_memshare", 49, "drivers/soc/qcom/memshare/msm_memshare.o"),
    ("minidump", 32, "drivers/soc/qcom/minidump_log.o drivers/soc/qcom/msm_minidump.o drivers/soc/qcom/minidump_smem.o"),
    ("mpam", 50, "drivers/soc/qcom/mpam/mpam.o drivers/soc/qcom/mpam/mpam_rpmsg.o"),
    ("mpam_msc", 1, "drivers/soc/qcom/mpam/mpam_msc.o"),
    ("mpam_msc_slc", 1, "drivers/soc/qcom/mpam/mpam_msc_slc.o"),
    ("platform_mpam", 50, "drivers/soc/qcom/mpam/platform_mpam.o"),
    ("slc_mpam", 50, "drivers/soc/qcom/mpam/slc_mpam.o"),
    ("msm_performance", 1, "drivers/soc/qcom/msm_performance.o"),
    ("msm_show_epoch", 1, "drivers/soc/qcom/msm_show_epoch.o"),
    ("panel_event_notifier", 1, "drivers/soc/qcom/panel_event_notifier.o"),
    ("pcie-pdc", 1, "drivers/soc/qcom/pcie-pdc.o"),
    ("pdr_interface", 20, "drivers/soc/qcom/pdr_interface.o"),
    ("pmic-glink-debug", 20, "drivers/soc/qcom/pmic-glink-debug.o"),
    ("pmic-pon-log", 19, "drivers/soc/qcom/pmic-pon-log.o"),
    ("qbt_handler", 1, "drivers/soc/qcom/qbt_handler.o"),
    ("qcom_aoss", 26, "drivers/soc/qcom/qcom_aoss.o"),
    ("qcom_cpu_vendor_hooks", 32, "drivers/soc/qcom/qcom_cpu_vendor_hooks.o"),
    ("qcom_cpucp", 1, "drivers/soc/qcom/qcom_cpucp.o"),
    ("qcom_cpuss_sleep_stats", 6, "drivers/soc/qcom/qcom_cpuss_sleep_stats.o"),
    ("qcom_cpuss_sleep_stats_v4", 1, "drivers/soc/qcom/qcom_cpuss_sleep_stats_v4.o"),
    ("qcom_dynamic_ramoops", 1, "drivers/soc/qcom/qcom_dynamic_ramoops.o"),
    ("qcom_ice", 6, "drivers/soc/qcom/ice.o"),
    ("qcom_logbuf_boot_log", 32, "drivers/soc/qcom/qcom_logbuf_boot_log.o"),
    ("qcom_logbuf_vendor_hooks", 32, "drivers/soc/qcom/qcom_logbuf_vendor_hooks.o"),
    ("qcom_pdr_msg", 40, "drivers/soc/qcom/qcom_pdr_msg.o"),
    ("qcom_ramdump", 1, "drivers/soc/qcom/qcom_ramdump.o"),
    ("qcom_rpmh", 26, "drivers/soc/qcom/rpmh-rsc.o drivers/soc/qcom/rpmh.o"),
    ("qcom_stats", 26, "drivers/soc/qcom/qcom_stats.o"),
    ("qcom_va_minidump", 32, "drivers/soc/qcom/qcom_va_minidump.o"),
    ("qcom_wdt_core", 32, "drivers/soc/qcom/qcom_wdt_core.o"),
    ("qfprom-sys", 1, "drivers/soc/qcom/qfprom-sys.o"),
    ("qmi_helpers", 1, "drivers/soc/qcom/qmi_encdec.o drivers/soc/qcom/qmi_interface.o"),
    ("qsee_ipc_irq_bridge", 35, "drivers/soc/qcom/qsee_ipc_irq_bridge.o"),
    ("qti_battery_debug", 20, "drivers/soc/qcom/qti_battery_debug.o"),
    ("qti_dmof_scmi", 1, "drivers/soc/qcom/qti_dmof_scmi.o"),
    ("qti_pmic_glink", 20, "drivers/soc/qcom/qti_pmic_glink.o"),
    ("secure_buffer", 44, "drivers/soc/qcom/secure_buffer.o"),
    ("smem", 1, "drivers/soc/qcom/smem.o"),
    ("smp2p", 26, "drivers/soc/qcom/smp2p.o"),
    ("smp2p_sleepstate", 1, "drivers/soc/qcom/smp2p_sleepstate.o"),
    ("socinfo", 1, "drivers/soc/qcom/socinfo.o"),
    ("sps_drv", 51, "drivers/soc/qcom/sps/bam.o drivers/soc/qcom/sps/sps.o drivers/soc/qcom/sps/sps_bam.o drivers/soc/qcom/sps/sps_dma.o drivers/soc/qcom/sps/sps_map.o drivers/soc/qcom/sps/sps_mem.o drivers/soc/qcom/sps/sps_rm.o"),
    ("sys_pm_vx", 26, "drivers/soc/qcom/sys_pm_vx.o"),
    ("sysmon_subsystem_stats", 1, "drivers/soc/qcom/sysmon_subsystem_stats.o"),
    ("tmecom-intf", 52, "drivers/soc/qcom/tmecom/tmecom.o drivers/soc/qcom/tmecom/tme_hwkm_master.o"),
    ("wcd_usbss_i2c", 53, "drivers/soc/qcom/wcd-usbss-regmap.o drivers/soc/qcom/wcd-usbss-tables.o drivers/soc/qcom/wcd-usbss-utils.o drivers/soc/qcom/wcd939x-i2c.o"),
    ("q2spi-geni", 54, "drivers/spi/q2spi-gsi.o drivers/spi/q2spi-msm-geni.o"),
    ("spi-msm-geni", 55, "drivers/spi/spi-msm-geni.o"),
    ("spmi-pmic-arb", 1, "drivers/spmi/spmi-pmic-arb.o"),
    ("spmi-pmic-arb-debug", 1, "drivers/spmi/spmi-pmic-arb-debug.o"),
    ("bcl_pmic5", 56, "drivers/thermal/qcom/bcl_pmic5.o"),
    ("bcl_soc", 57, "drivers/thermal/qcom/bcl_soc.o"),
    ("cpu_hotplug", 1, "drivers/thermal/qcom/cpu_hotplug.o"),
    ("ddr_cdev", 1, "drivers/thermal/qcom/ddr_cdev.o"),
    ("qcom-spmi-temp-alarm", 1, "drivers/thermal/qcom/qcom-spmi-temp-alarm.o"),
    ("qcom_tsens", 56, "drivers/thermal/qcom/tsens-8960.o drivers/thermal/qcom/tsens-v0_1.o drivers/thermal/qcom/tsens-v1.o drivers/thermal/qcom/tsens-v2.o drivers/thermal/qcom/tsens.o"),
    ("qti_cpufreq_cdev", 1, "drivers/thermal/qcom/qti_cpufreq_cdev.o"),
    ("qti_devfreq_cdev", 1, "drivers/thermal/qcom/qti_devfreq_cdev.o"),
    ("qti_qmi_cdev", 57, "drivers/thermal/qcom/qmi_cooling.o drivers/thermal/qcom/thermal_mitigation_device_service_v01.o"),
    ("qti_qmi_sensor_v2", 57, "drivers/thermal/qcom/qmi_sensors_v2.o drivers/thermal/qcom/thermal_sensor_service_v02.o"),
    ("qti_thermal_vendor_hooks", 1, "drivers/thermal/qcom/qti_thermal_vendor_hooks.o"),
    ("qti_userspace_cdev", 1, "drivers/thermal/qcom/qti_userspace_cdev.o"),
    ("thermal_config", 1, "drivers/thermal/qcom/thermal_config.o"),
    ("thermal_pause", 1, "drivers/thermal/qcom/thermal_pause.o"),
    ("hvc_gunyah", 58, "drivers/tty/hvc/hvc_gunyah.o"),
    ("msm_geni_serial", 59, "drivers/tty/serial/msm_geni_serial.o"),
    ("ufs-qcom", 60, "drivers/ufs/host/ufs-qcom.o"),
    ("ufshcd-crypto-qti", 61, "drivers/ufs/host/ufshcd-crypto-qti.o"),
    ("msm_sharedmem", 6, "drivers/uio/msm_sharedmem/msm_sharedmem.o"),
    ("dwc3-msm", 62, "drivers/usb/dwc3/debug_ipc.o drivers/usb/dwc3/dwc3-msm-core.o drivers/usb/dwc3/dwc3-msm-ops.o"),
    ("f_fs_ipc_log", 19, "drivers/usb/gadget/function/f_fs_ipc_log.o"),
    ("usb_f_ccid", 63, "drivers/usb/gadget/function/f_ccid.o"),
    ("usb_f_cdev", 1, "drivers/usb/gadget/function/f_cdev.o"),
    ("usb_f_gsi", 64, "drivers/usb/gadget/function/f_gsi.o drivers/usb/gadget/function/rndis.o"),
    ("usb_f_qdss", 64, "drivers/usb/gadget/function/f_qdss.o drivers/usb/gadget/function/u_qdss.o"),
    ("phy-generic", 65, "drivers/usb/phy/phy-generic.o"),
    ("phy-msm-m31-eusb2", 6, "drivers/usb/phy/phy-msm-m31-eusb2.o"),
    ("phy-msm-snps-eusb2", 6, "drivers/usb/phy/phy-msm-snps-eusb2.o"),
    ("phy-msm-ssusb-qmp", 1, "drivers/usb/phy/phy-msm-ssusb-qmp.o"),
    ("phy-qcom-emu", 1, "drivers/usb/phy/phy-qcom-emu.o"),
    ("nb7vpq904m", 1, "drivers/usb/redriver/nb7vpq904m.o"),
    ("redriver", 1, "drivers/usb/redriver/redriver.o"),
    ("repeater", 1, "drivers/usb/repeater/repeater.o"),
    ("repeater-qti-pmic-eusb2", 1, "drivers/usb/repeater/repeater-qti-pmic-eusb2.o"),
    ("ucsi_qti_glink", 20, "drivers/usb/typec/ucsi/ucsi_qti_glink.o"),
    ("gh_ctrl", 66, "drivers/virt/gunyah/gh_ctrl.o"),
    ("gh_dbl", 66, "drivers/virt/gunyah/gh_dbl.o"),
    ("gh_irq_lend", 58, "drivers/virt/gunyah/gh_irq_lend.o"),
    ("gh_mem_notifier", 67, "drivers/virt/gunyah/gh_mem_notifier.o"),
    ("gh_msgq", 66, "drivers/virt/gunyah/gh_msgq.o"),
    ("gh_panic_notifier", 58, "drivers/virt/gunyah/gh_panic_notifier.o"),
    ("gh_rm_booster", 67, "drivers/virt/gunyah/gh_rm_booster.o"),
    ("gh_rm_drv", 67, "drivers/virt/gunyah/gh_rm_core.o drivers/virt/gunyah/gh_rm_iface.o"),
    ("gh_virt_wdt", 32, "drivers/virt/gunyah/gh_virt_wdt.o"),
    ("gunyah_loader", 58, "drivers/virt/gunyah/gh_main.o drivers/virt/gunyah/gh_secure_vm_virtio_backend.o drivers/virt/gunyah/gh_secure_vm_loader.o drivers/virt/gunyah/gh_proxy_sched.o"),
    ("msm_sysstats", 8, "kernel/msm_sysstats.o"),
    ("qcom_ipc_logging", 19, "kernel/trace/ipc_logging.o kernel/trace/ipc_logging_debug.o"),
    ("mac80211", 68, "net/mac80211/aead_api.o net/mac80211/aes_cmac.o net/mac80211/aes_gmac.o net/mac80211/agg-rx.o net/mac80211/agg-tx.o net/mac80211/airtime.o net/mac80211/cfg.o net/mac80211/chan.o net/mac80211/driver-ops.o net/mac80211/eht.o net/mac80211/nan.o net/mac80211/ethtool.o net/mac80211/fils_aead.o net/mac80211/he.o net/mac80211/ht.o net/mac80211/ibss.o net/mac80211/iface.o net/mac80211/key.o net/mac80211/link.o net/mac80211/main.o net/mac80211/mlme.o net/mac80211/ocb.o net/mac80211/offchannel.o net/mac80211/parse.o net/mac80211/rate.o net/mac80211/rx.o net/mac80211/s1g.o net/mac80211/scan.o net/mac80211/spectmgmt.o net/mac80211/sta_info.o net/mac80211/status.o net/mac80211/tdls.o net/mac80211/tkip.o net/mac80211/trace.o net/mac80211/tx.o net/mac80211/util.o net/mac80211/vht.o net/mac80211/wbrf.o net/mac80211/wep.o net/mac80211/wme.o net/mac80211/wpa.o net/mac80211/pm.o"),
    ("qrtr", 69, "net/qrtr/af_qrtr.o net/qrtr/ns.o"),
    ("qrtr-gunyah", 69, "net/qrtr/gunyah.o"),
    ("qrtr-mhi", 70, "net/qrtr/mhi.o"),
    ("qrtr-smd", 71, "net/qrtr/smd.o"),
    ("qrtr-tun", 69, "net/qrtr/tun.o"),
    ("cfg80211", 72, "net/wireless/ap.o net/wireless/chan.o net/wireless/core.o net/wireless/ethtool.o net/wireless/ibss.o net/wireless/mesh.o net/wireless/mlme.o net/wireless/nl80211.o net/wireless/ocb.o net/wireless/michael-mic.o net/wireless/pmsr.o net/wireless/radiotap.o net/wireless/reg.o net/wireless/scan.o net/wireless/sme.o net/wireless/sysfs.o net/wireless/trace.o net/wireless/util.o net/wireless/shipped-certs.o net/wireless/of.o"),
    ("snd-usb-audio-qmi", 73, "sound/usb/usb_audio_qmi_svc.o sound/usb/usb_audio_qmi_v01.o"),
)


def kbuild():
    lines = [KBUILD]
    for name, index, objects in MODULES:
        lines.append(f"obj-m += {name}.o\n{name}-y := {objects}\n")
        flags = "".join(" " + (f if f.startswith("-") else "-I$(M)/" + f)
                        for f in FLAGS[index].split())
        for obj in objects.split():
            lines.append(f"CFLAGS_{obj} += -I$(M)/{Path(obj).parent}{flags}\n")
        lines.append("\n")
    return "".join(lines)
