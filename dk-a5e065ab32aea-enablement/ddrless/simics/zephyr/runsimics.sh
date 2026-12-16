#!/bin/bash

set -eo pipefail

# ============================
# Usage check
# ============================
COMMAND="${1:-}"

if [[ -z "$COMMAND" ]]; then
    echo "Usage: $0 clean"
    echo "       $0 <qspi|backdoor> <binaries_path>"
    exit 1
fi

BINARIES_PATH="$2"

# ============================
# Validate path (for commands that need it)
# ============================
if [[ "$COMMAND" != "clean" ]]; then
    if [[ -z "$BINARIES_PATH" ]]; then
        echo "[ERROR] Binaries path is required for '$COMMAND' command"
        echo "Usage: $0 $COMMAND <binaries_path>"
        exit 1
    fi
    if [[ ! -d "$BINARIES_PATH" ]]; then
        echo "[ERROR] Binaries path '$BINARIES_PATH' does not exist or is not a directory"
        exit 1
    fi

    # Convert BINARIES_PATH to absolute path
    if [[ "$BINARIES_PATH" != /* ]]; then
        BINARIES_PATH="$(readlink -f "$BINARIES_PATH")"
    fi
    echo "[INFO] Binaries path: $BINARIES_PATH"
fi

# ============================
# Paths: scenarios live under this script dir; Simics project deploys one level up
# ============================
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SIMICS_PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# ============================
# Clean command
# ============================
if [[ "$COMMAND" == "clean" ]]; then
    echo "[INFO] Cleaning Simics project files in $SIMICS_PROJECT_DIR ..."

    # Remove project files from the shared Simics project directory
    (
        cd "$SIMICS_PROJECT_DIR" || { echo "[ERROR] Cannot cd to Simics project dir: $SIMICS_PROJECT_DIR"; exit 1; }
        rm -rf \
            .modcache \
            .project-properties \
            .package-list \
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

BOOTMODE="$COMMAND"
echo "[INFO] Boot mode: $BOOTMODE"

# ============================
# Set boot directory and scenario
# ============================
if [[ "$BOOTMODE" == "qspi" ]]; then
    BOOTDIR="qspi_boot"
    SIMICS_SCENARIO="$BOOTDIR/qspi_gsrd.simics"

    # Define image file paths
    QSPI_IMAGE_FILE="$BINARIES_PATH/qspi_image_jic.rpd"

    # ============================
    # Verify files and update Simics scenario
    # ============================
    echo "[INFO] Simics scenario: $SIMICS_SCENARIO"
    echo "[INFO] QSPI image file: $QSPI_IMAGE_FILE"

    if [[ -f "$QSPI_IMAGE_FILE" && -f "$SIMICS_SCENARIO" ]]; then
        echo "[INFO] Updating Simics script: $SIMICS_SCENARIO"
        sed -i \
            -e "s|^\$qspi_image_filename *= *\"[^\"]*\"|\$qspi_image_filename = \"$QSPI_IMAGE_FILE\"|" \
            "$SIMICS_SCENARIO"
        echo "[INFO] Simics script updated successfully."
    else
        echo "[WARN] Missing one or more required files:"
        [[ ! -f "$SIMICS_SCENARIO" ]] && echo "  - Simics scenario: $SIMICS_SCENARIO"
        [[ ! -f "$QSPI_IMAGE_FILE" ]] && echo "  - QSPI image file: $QSPI_IMAGE_FILE"
        exit 1
    fi
elif [[ "$BOOTMODE" == "backdoor" ]]; then
    BOOTDIR="backdoor_boot"
    SIMICS_SCENARIO="$BOOTDIR/backdoor_gsrd.simics"

    # Define image file paths
    ATF_BL2_FILE="$BINARIES_PATH/bl2.bin"
    ATF_BL31_FILE="$BINARIES_PATH/bl31.bin"
    ZEPHYR_ELF_FILE="$BINARIES_PATH/zephyr.elf"

    # ============================
    # Verify files and update Simics scenario
    # ============================
    echo "[INFO] Simics scenario: $SIMICS_SCENARIO"
    echo "[INFO] ATF BL2 file: $ATF_BL2_FILE"
    echo "[INFO] ATF BL31 file: $ATF_BL31_FILE"
    echo "[INFO] Zephyr ELF file: $ZEPHYR_ELF_FILE"

    if [[ -f "$ATF_BL2_FILE" && -f "$ATF_BL31_FILE" && -f "$ZEPHYR_ELF_FILE" && -f "$SIMICS_SCENARIO" ]]; then
        echo "[INFO] Updating Simics script: $SIMICS_SCENARIO"
        sed -i \
            -e "s|^\$fsbl_image_filename *= *\"[^\"]*\"|\$fsbl_image_filename = \"$ATF_BL2_FILE\"|" \
            -e "s|^\$bl31_image_filename *= *\"[^\"]*\"|\$bl31_image_filename = \"$ATF_BL31_FILE\"|" \
            -e "s|^\$zephyr_image_filename *= *\"[^\"]*\"|\$zephyr_image_filename = \"$ZEPHYR_ELF_FILE\"|" \
            "$SIMICS_SCENARIO"
        echo "[INFO] Simics script updated successfully."
    else
        echo "[WARN] Missing one or more required files:"
        [[ ! -f "$SIMICS_SCENARIO" ]] && echo "  - Simics scenario: $SIMICS_SCENARIO"
        [[ ! -f "$ATF_BL2_FILE" ]] && echo "  - ATF BL2 file: $ATF_BL2_FILE"
        [[ ! -f "$ATF_BL31_FILE" ]] && echo "  - ATF BL31 file: $ATF_BL31_FILE"
        [[ ! -f "$ZEPHYR_ELF_FILE" ]] && echo "  - Zephyr ELF file: $ZEPHYR_ELF_FILE"
        exit 1
    fi
fi

if [[ -z "${SIMICS_SCENARIO:-}" ]]; then
    echo "[ERROR] Unsupported boot mode '$BOOTMODE' (supported: qspi, backdoor)"
    exit 1
fi
# ============================
# Deploy & Build Simics project (shared under simics/)
# ============================
echo "[INFO] Checking for existing Simics project in $SIMICS_PROJECT_DIR ..."
SIMICS_TARGET="targets/agilex5e-universal/agilex5e-universal.simics"
SIMICS_BINARY="./simics"

(
    cd "$SIMICS_PROJECT_DIR" || { echo "[ERROR] Cannot cd to Simics project dir: $SIMICS_PROJECT_DIR"; exit 1; }

    if find modules -type f \( -name "Makefile" -o -name "*.py" \) 2>/dev/null | grep -q . && [[ -f "$SIMICS_TARGET" && -f "$SIMICS_BINARY" ]]; then
        echo "[INFO] Existing Simics project and binary detected. Skipping deploy and build."
    else
        echo "[INFO] Simics project or binary missing. Deploying and building..."
        simics_alterafpga_cli --deploy agilex5e-universal
        make
    fi

    # ============================
    # Launch simulation
    # ============================
    echo "[INFO] Starting Simics simulation with scenario $SCRIPT_DIR/$SIMICS_SCENARIO ..."
    ./simics "$SCRIPT_DIR/$SIMICS_SCENARIO"
)
