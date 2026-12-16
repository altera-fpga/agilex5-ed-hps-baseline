#!/usr/bin/env bash
# Copyright (c) 2026 Altera Corporation
# SPDX-License-Identifier: Apache-2.0
#
# Launch Simics for the baseline-a55 Zephyr images on the Agilex 5 E-Series
# DevKit. Static scenarios under sd_boot/ and qspi_boot/; this script
# sed-patches absolute image paths, then starts Simics.
#
#   ./runsimics.sh clean
#   ./runsimics.sh <sd|qspi> [binaries_path]
#
# <binaries_path> defaults to ../../software/zephyr/output_files.
# Put simics / simics_intelfpga_cli on PATH.
# After Simics starts, type: run
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Design Simics project root (parent of this zephyr/ folder).
SIMICS_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ZEPHYR_SW_DIR="$(cd "${SCRIPT_DIR}/../../software/zephyr" && pwd)"
DEFAULT_BINARIES="${ZEPHYR_SW_DIR}/output_files"

COMMAND="${1:-}"

if [[ -z "${COMMAND}" ]]; then
	echo "Usage: $0 clean"
	echo "       $0 <sd|qspi> [binaries_path]"
	echo "  binaries_path defaults to ${DEFAULT_BINARIES}"
	exit 1
fi

# ============================
# Clean command
# ============================
if [[ "${COMMAND}" == "clean" ]]; then
	echo "[INFO] Cleaning Simics project files under ${SIMICS_ROOT} ..."
	(
		cd "${SIMICS_ROOT}" || { echo "[ERROR] Cannot cd to ${SIMICS_ROOT}"; exit 1; }
		rm -rf \
			.modcache \
			.project-properties \
			CMakeLists.txt \
			GNUmakefile \
			bin \
			cmake-wrapper.mk \
			compiler.mk \
			config.mk \
			documentation \
			gui-requirements.txt \
			linux64 \
			modules \
			requirements.txt \
			simics \
			simics-riscfree \
			targets
	)
	echo "[INFO] Cleanup complete."
	exit 0
fi

BOOT_MODE="${COMMAND}"
BINARIES_PATH="${2:-${DEFAULT_BINARIES}}"

case "${BOOT_MODE}" in
	sd|qspi) ;;
	*)
		echo "[ERROR] Boot mode must be sd or qspi (got '${BOOT_MODE}')" >&2
		echo "Usage: $0 <sd|qspi> [binaries_path]" >&2
		exit 1
		;;
esac

if [[ ! -d "${BINARIES_PATH}" ]]; then
	echo "[ERROR] Binaries path '${BINARIES_PATH}' does not exist or is not a directory" >&2
	exit 1
fi
if [[ "${BINARIES_PATH}" != /* ]]; then
	BINARIES_PATH="$(readlink -f "${BINARIES_PATH}")"
fi
echo "[INFO] Boot mode: ${BOOT_MODE}"
echo "[INFO] Binaries path: ${BINARIES_PATH}"

BL2_BOOT=""
if [[ -f "${BINARIES_PATH}/.gsrd_bl2_boot" ]]; then
	BL2_BOOT="$(head -1 "${BINARIES_PATH}/.gsrd_bl2_boot")"
elif [[ -f "${BINARIES_PATH}/.bl2_boot_source" ]]; then
	BL2_BOOT="$(head -1 "${BINARIES_PATH}/.bl2_boot_source")"
fi
if [[ -n "${BL2_BOOT}" && "${BL2_BOOT}" != "${BOOT_MODE}" ]]; then
	echo "WARNING: BL2 was built for ${BL2_BOOT}, you asked for ${BOOT_MODE}." >&2
	echo "         Run 'make ${BOOT_MODE}' in ${ZEPHYR_SW_DIR} first." >&2
fi

BL2_IMAGE="${BINARIES_PATH}/bl2.bin"
MEDIA_IMAGE=""
BOOTDIR=""
SIMICS_SCENARIO=""

case "${BOOT_MODE}" in
	sd)
		BOOTDIR="sd_boot"
		SIMICS_SCENARIO="${SCRIPT_DIR}/${BOOTDIR}/sd_gsrd.simics"
		MEDIA_IMAGE="${BINARIES_PATH}/sdcard.img"
		;;
	qspi)
		BOOTDIR="qspi_boot"
		SIMICS_SCENARIO="${SCRIPT_DIR}/${BOOTDIR}/qspi_gsrd.simics"
		MEDIA_IMAGE="${BINARIES_PATH}/zephyr_boot.rpd"
		if [[ ! -s "${MEDIA_IMAGE}" ]]; then
			echo "ERROR: Simics QSPI boot needs ${MEDIA_IMAGE}" >&2
			echo "       Build software with 'make qspi' in ${ZEPHYR_SW_DIR}, then create" >&2
			echo "       zephyr_boot.rpd (see ${ZEPHYR_SW_DIR}/scripts/README.md)." >&2
			echo "       zephyr_boot.jic is for the Quartus programmer, not Simics." >&2
			exit 1
		fi
		;;
esac

if [[ ! -s "${MEDIA_IMAGE}" || ! -s "${BL2_IMAGE}" ]]; then
	echo "ERROR: boot image or BL2 missing." >&2
	echo "       image: ${MEDIA_IMAGE}" >&2
	echo "       bl2:   ${BL2_IMAGE}" >&2
	echo "       Build that boot source first (make sd or make qspi in ${ZEPHYR_SW_DIR};" >&2
	echo "       for QSPI also create zephyr_boot.rpd - see scripts/README.md)." >&2
	exit 1
fi

if [[ ! -f "${SIMICS_SCENARIO}" ]]; then
	echo "ERROR: Simics scenario missing: ${SIMICS_SCENARIO}" >&2
	exit 1
fi

echo "[INFO] Simics scenario: ${SIMICS_SCENARIO}"
echo "[INFO] Updating Simics script with absolute image paths..."
case "${BOOT_MODE}" in
	sd)
		sed -i \
			-e "s|^\$fsbl_image_filename *= *\"[^\"]*\"|\$fsbl_image_filename = \"${BL2_IMAGE}\"|" \
			-e "s|^\$sd_image_filename *= *\"[^\"]*\"|\$sd_image_filename = \"${MEDIA_IMAGE}\"|" \
			"${SIMICS_SCENARIO}"
		;;
	qspi)
		sed -i \
			-e "s|^\$fsbl_image_filename *= *\"[^\"]*\"|\$fsbl_image_filename = \"${BL2_IMAGE}\"|" \
			-e "s|^\$qspi_image_filename *= *\"[^\"]*\"|\$qspi_image_filename = \"${MEDIA_IMAGE}\"|" \
			"${SIMICS_SCENARIO}"
		;;
esac
echo "[INFO] Simics script updated successfully."

# ============================
# Deploy & Build Simics project
# ============================
echo "[INFO] Checking for existing Simics project under ${SIMICS_ROOT} ..."
SIMICS_TARGET="${SIMICS_ROOT}/targets/agilex5e-universal/agilex5e-universal.simics"
SIMICS_BINARY="${SIMICS_ROOT}/simics"

cd "${SIMICS_ROOT}"
if find modules -type f \( -name "Makefile" -o -name "*.py" \) 2>/dev/null | grep -q . && \
	[[ -f "${SIMICS_TARGET}" && -x "${SIMICS_BINARY}" ]]; then
	echo "[INFO] Existing Simics project and binary detected. Skipping deploy and build."
else
	if ! command -v simics_intelfpga_cli >/dev/null 2>&1; then
		echo "ERROR: simics_intelfpga_cli not found on PATH." >&2
		echo "       Put Simics on PATH, then re-run this script." >&2
		exit 1
	fi
	echo "[INFO] Simics project or binary missing. Deploying and building..."
	simics_intelfpga_cli --deploy agilex5e-universal
	make
fi

echo "Boot source:    ${BOOT_MODE}"
echo "Simics project: ${SIMICS_ROOT}"
echo "Image:          ${MEDIA_IMAGE}"
echo "BL2 (FSBL):     ${BL2_IMAGE}"
echo "Script:         ${SIMICS_SCENARIO}"
echo "[INFO] Starting Simics simulation with scenario ${SIMICS_SCENARIO} ..."
echo "At the prompt, type: run"
echo "(Close the session or press Ctrl-C to stop.)"

exec ./simics "${SIMICS_SCENARIO}"
