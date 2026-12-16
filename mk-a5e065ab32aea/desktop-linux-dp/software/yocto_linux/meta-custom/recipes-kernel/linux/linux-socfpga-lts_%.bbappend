# Append GSRD specific kernel config fragments and Patches.
FILESEXTRAPATHS:prepend := "${THISDIR}/device-tree:${THISDIR}/linux-socfpga-lts/configs:${THISDIR}/linux-socfpga-lts/patches:"

python () {
    import os

    enable = d.getVar("FPGA_CORE_PGM_ENABLE") or "0"

    #
    # CUSTOM_LINUX_DTS_FILE is required when FPGA_CORE_PGM_ENABLE == "1" and
    # optional otherwise, but when it IS set we always compile it and use the
    # resulting DTB in the FIT image regardless of FPGA programming mode.
    # This ensures board-specific DTS changes (e.g. console UART) take effect
    # even when FPGA_CORE_PGM_ENABLE = "0".
    #
    custom_dts = d.getVar("CUSTOM_LINUX_DTS_FILE")

    if enable == "1":
        if not custom_dts:
            bb.fatal("CUSTOM_LINUX_DTS_FILE must be set when FPGA_CORE_PGM_ENABLE = 1")

    if custom_dts:
        dtb = os.path.basename(custom_dts).replace(".dts", ".dtb")
        d.setVar("FPGA_LINUX_DTB_FILE", dtb)
    else:
        d.setVar("FPGA_LINUX_DTB_FILE", "")

    #
    # LINUX_DTS_FILE is ALWAYS required
    #
    linux_dts = d.getVar("LINUX_DTS_FILE")
    if not linux_dts:
        bb.fatal("LINUX_DTS_FILE must be set (base Linux DTS missing)")

    linux_dtb = os.path.basename(linux_dts).replace(".dts", ".dtb")
    d.setVar("LINUX_DTB_FILE", linux_dtb)
}


#KERNEL_DEVICETREE:append = " intel/${FPGA_LINUX_DTB_FILE}"
KERNEL_DEVICETREE:append = "${@(' intel/%s' % d.getVar('FPGA_LINUX_DTB_FILE')) if d.getVar('FPGA_LINUX_DTB_FILE') else ''}"


#IMAGE_BOOT_FILES:append = " ${FPGA_LINUX_DTB_FILE}"
IMAGE_BOOT_FILES:append = "${@(' %s' % d.getVar('FPGA_LINUX_DTB_FILE')) if d.getVar('FPGA_LINUX_DTB_FILE') else ''}"


SRC_URI:append = " file://agilex5.scc \
		   file://edac.scc \
		   file://initrd.scc \
		   file://jffs2.scc \
		   file://sensors.scc \
		   file://ubifs.scc \
           file://usbedac.scc \
           file://drm.scc \
"

# Auto-add all DTS / DTSI into SRC_URI at PARSE TIME
python __anonymous () {
    import os

    layerdir = d.getVar("LAYERDIR_meta_custom")
    tree = os.path.join(layerdir, "recipes-kernel/linux/device-tree")

    if not os.path.isdir(tree):
        bb.fatal("Device-tree folder not found: %s" % tree)

    for fname in os.listdir(tree):
        if fname.endswith(".dts") or fname.endswith(".dtsi"):
            #bb.note("Adding to SRC_URI at parse time: %s" % fname)
            d.appendVar("SRC_URI", " file://%s" % fname)
}

do_patch:append() {

    DTS_SRC_DIR="${WORKDIR}/sources"
    DTS_DST_DIR="${S}/arch/arm64/boot/dts/intel"
    MAKEFILE="${DTS_DST_DIR}/Makefile"

    enable="${FPGA_CORE_PGM_ENABLE}"

    #
    # Install CUSTOM_LINUX_DTS_FILE whenever it is set (not just when
    # FPGA_CORE_PGM_ENABLE = 1) so board-specific DTS overrides (console
    # UART, GPIO, etc.) are always compiled into the kernel and used in the
    # FIT image regardless of FPGA programming mode.
    #
    if [ -n "${CUSTOM_LINUX_DTS_FILE}" ]; then
        if [ ! -f "${DTS_SRC_DIR}/${CUSTOM_LINUX_DTS_FILE}" ]; then
            bbfatal "CUSTOM_LINUX_DTS_FILE ${CUSTOM_LINUX_DTS_FILE} not found in ${DTS_SRC_DIR}"
        fi

        install -m 0644 "${DTS_SRC_DIR}/${CUSTOM_LINUX_DTS_FILE}" "${DTS_DST_DIR}"
    fi

    #
    # Copy all DTSI files into kernel source
    #
    find "${DTS_SRC_DIR}" -type f -name "*.dtsi" | while read DTSI; do
        BASENAME=$(basename "${DTSI}")
        install -m 0644 "${DTSI}" "${DTS_DST_DIR}/${BASENAME}"
    done

    #
    # Add DTB entry to kernel Makefile whenever a custom DTB is set
    #
    if [ -n "${FPGA_LINUX_DTB_FILE}" ]; then
        if ! grep -Fq "${FPGA_LINUX_DTB_FILE}" "${MAKEFILE}"; then
            echo "dtb-\$(CONFIG_ARCH_INTEL_SOCFPGA) += ${FPGA_LINUX_DTB_FILE}" >> "${MAKEFILE}"
        fi
    fi
}


addtask do_patch after do_unpack before do_configure
