cmake_minimum_required(VERSION 3.20.0)

# =============================================================================
# Zephyr hello world for ddrless OCRAM boot
#
# Boot chain packed into the QSPI JIC:
#   BL2  @ 0x00000000  (init HPS clocks, enables HPS-FPGA bridges, jumps to BL31)
#   BL31 @ 0x00010000  (EL3 runtime services, drops to EL1, jumps to BL33)
#   BL33 @ 0x00030000  (this Zephyr application)
#
# ATF is built with A5E_HPS_OCRAM_BOOT=1 (skip storage/FIP loading, OCRAM layout,
# and DDR/IOSSM/comboPHY init).
# all three images are pre-loaded by the SDM from the JIC into OCRAM before
# the HPS is released.
#
# Invoked by build.sh via:
#   west build -b intel_socfpga_agilex5_socdk <script_dir> \
#              --build-dir <script_dir>/build/zephyr_build \
#              -- -DCROSS_COMPILE=<prefix> -DSOF_PATH=<path/to/ddrless.sof> \
#                 -DATF_REPO=<url> -DATF_TAG=<tag>
#
# Output: build/fpga_binaries/qspi_image.jic (and .rpd)
# =============================================================================

###############################################################################
# Zephyr application
###############################################################################
find_package(Zephyr REQUIRED HINTS $ENV{ZEPHYR_BASE})
project(zephyr_hello_world)
target_sources(app PRIVATE hello-world-app/main.c)

# ---------------------------------------------------------------------------
# ATF + QSPI JIC build
#
# Activated when SOF_PATH is passed at configure time (via west build --):
#   west build ... -- -DCROSS_COMPILE=<prefix> -DSOF_PATH=/path/to/ddrless.sof
# ---------------------------------------------------------------------------
if(DEFINED SOF_PATH AND SOF_PATH)
    if(NOT EXISTS "${SOF_PATH}")
        message(FATAL_ERROR "SOF not found: ${SOF_PATH}\n"
                            "Build the FPGA hardware design first.")
    endif()

    set(PATCHES_DIR  "${CMAKE_SOURCE_DIR}/patches")
    set(FPGA_BIN_DIR "${CMAKE_BINARY_DIR}/fpga_binaries")
    set(ATF_DIR      "${CMAKE_BINARY_DIR}/arm-trusted-firmware")

    set(ATF_REPO "https://github.com/altera-fpga/arm-trusted-firmware.git" CACHE STRING "ATF git repository")
    set(ATF_TAG  "QPDS26.3.1_REL_BASELINE_PR" CACHE STRING "ATF git tag")
    set(BL33_BASE "0x00030000")

    cmake_host_system_information(RESULT _nproc QUERY NUMBER_OF_LOGICAL_CORES)
    file(MAKE_DIRECTORY "${FPGA_BIN_DIR}")

    find_program(QUARTUS_PFG NAMES quartus_pfg REQUIRED)

    include(ExternalProject)

    ExternalProject_Add(atf_project
        GIT_REPOSITORY  "${ATF_REPO}"
        GIT_TAG         "${ATF_TAG}"
        SOURCE_DIR      "${ATF_DIR}"
        PATCH_COMMAND
            sh -c "git apply --check \"${PATCHES_DIR}/atf_ocram_boot.patch\" 2>/dev/null \
                   && git apply \"${PATCHES_DIR}/atf_ocram_boot.patch\" \
                   || echo 'ATF: ocram_boot patch already applied'"
        CONFIGURE_COMMAND ""
        BUILD_IN_SOURCE   ON
        BUILD_COMMAND
            sh -c "make PLAT=agilex5 \
                        CROSS_COMPILE=${CROSS_COMPILE} \
                        SOCFPGA_BOOT_SOURCE_SDMMC=1 \
                        A5E_HPS_OCRAM_BOOT=1 \
                        PRELOADED_BL33_BASE=${BL33_BASE} \
                        LOG_LEVEL=40 \
                        -j${_nproc} bl2 bl31"
        INSTALL_COMMAND ""
        BUILD_BYPRODUCTS
            "${ATF_DIR}/build/agilex5/release/bl2.bin"
            "${ATF_DIR}/build/agilex5/release/bl31.bin"
    )

    set(ATF_RELEASE "${ATF_DIR}/build/agilex5/release")
    set(BL2_HEX       "${FPGA_BIN_DIR}/bl2.hex")
    set(BL31_HEX      "${FPGA_BIN_DIR}/bl31.hex")
    set(ZEPHYR_HEX    "${FPGA_BIN_DIR}/zephyr.hex")
    set(MERGED_HEX    "${FPGA_BIN_DIR}/bl2_bl31_zephyr.hex")
    set(SOF_IN_BIN    "${FPGA_BIN_DIR}/ddrless.sof")
    set(QSPI_JIC      "${FPGA_BIN_DIR}/qspi_image.jic")
    set(QSPI_RPD      "${FPGA_BIN_DIR}/qspi_image_jic.rpd")
    set(QSPI_MAP      "${FPGA_BIN_DIR}/qspi_image_jic.map")
    set(QSPI_PFG      "${FPGA_BIN_DIR}/qspi_image.pfg")
    set(BUILD_DONE    "${FPGA_BIN_DIR}/build.done")

    add_custom_command(
        OUTPUT "${BL2_HEX}"
        COMMAND "${CROSS_COMPILE}objcopy"
                -I binary -O ihex --change-addresses=0x00000000
                "${ATF_RELEASE}/bl2.bin" "${BL2_HEX}"
        DEPENDS atf_project
        COMMENT "Generating bl2.hex"
    )

    add_custom_command(
        OUTPUT "${BL31_HEX}"
        COMMAND "${CROSS_COMPILE}objcopy"
                -I binary -O ihex --change-addresses=0x00010000
                "${ATF_RELEASE}/bl31.bin" "${BL31_HEX}"
        DEPENDS atf_project
        COMMENT "Generating bl31.hex"
    )

    # Convert from zephyr.bin, not zephyr.elf: the ELF-derived hex splits records
    # at section boundaries and quartus_pfg rejects it ("Corrupted SOF information").
    add_custom_command(
        OUTPUT "${ZEPHYR_HEX}"
        COMMAND "${CROSS_COMPILE}objcopy"
                -I binary -O ihex --change-addresses=${BL33_BASE}
                "${CMAKE_BINARY_DIR}/zephyr/zephyr.bin" "${ZEPHYR_HEX}"
        DEPENDS zephyr_final
        COMMENT "Generating zephyr.hex"
    )

    # Merge: strip EOF record from BL2 and BL31, then append Zephyr hex
    file(WRITE "${CMAKE_BINARY_DIR}/merge_hex.sh"
        "#!/bin/sh\nset -e\n"
        "head -n -1 \"${BL2_HEX}\"    >  \"${MERGED_HEX}\"\n"
        "head -n -1 \"${BL31_HEX}\"   >> \"${MERGED_HEX}\"\n"
        "cat        \"${ZEPHYR_HEX}\" >> \"${MERGED_HEX}\"\n"
    )

    add_custom_command(
        OUTPUT "${MERGED_HEX}"
        COMMAND sh "${CMAKE_BINARY_DIR}/merge_hex.sh"
        DEPENDS "${BL2_HEX}" "${BL31_HEX}" "${ZEPHYR_HEX}"
        COMMENT "Merging BL2 + BL31 + Zephyr into bl2_bl31_zephyr.hex"
    )

    add_custom_command(
        OUTPUT "${SOF_IN_BIN}"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different "${SOF_PATH}" "${SOF_IN_BIN}"
        COMMENT "Copying ddrless.sof to fpga_binaries"
    )

    add_custom_command(
        OUTPUT "${QSPI_JIC}" "${QSPI_RPD}" "${QSPI_MAP}" "${QSPI_PFG}"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${CMAKE_SOURCE_DIR}/qspi_image.pfg" "${QSPI_PFG}"
        COMMAND "${QUARTUS_PFG}" -c qspi_image.pfg
        WORKING_DIRECTORY "${FPGA_BIN_DIR}"
        DEPENDS "${SOF_IN_BIN}" "${MERGED_HEX}" "${CMAKE_SOURCE_DIR}/qspi_image.pfg"
        COMMENT "Generating QSPI JIC, RPD and MAP"
    )

    # Every file listed here is a deliverable; fail the build if one is missing.
    set(OUTPUT_FILES
        "${SOF_IN_BIN}" "${BL2_HEX}" "${BL31_HEX}" "${ZEPHYR_HEX}" "${MERGED_HEX}"
        "${QSPI_PFG}" "${QSPI_JIC}" "${QSPI_RPD}" "${QSPI_MAP}")
    file(WRITE "${CMAKE_BINARY_DIR}/check_outputs.sh" "#!/bin/sh\nrc=0\n")
    foreach(_f IN LISTS OUTPUT_FILES)
        file(APPEND "${CMAKE_BINARY_DIR}/check_outputs.sh"
            "[ -s \"${_f}\" ] || { echo \"ERROR: missing build output ${_f}\" >&2; rc=1; }\n")
    endforeach()
    file(APPEND "${CMAKE_BINARY_DIR}/check_outputs.sh" "exit $rc\n")

    add_custom_command(
        OUTPUT "${BUILD_DONE}"
        COMMAND sh "${CMAKE_BINARY_DIR}/check_outputs.sh"
        COMMAND ${CMAKE_COMMAND} -E touch "${BUILD_DONE}"
        DEPENDS ${OUTPUT_FILES}
        COMMENT "Checking build outputs"
    )

    add_custom_target(qspi_image ALL DEPENDS "${BUILD_DONE}")
endif()
