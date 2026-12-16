#!/bin/bash

set -eo pipefail

# ============================
# Usage check
# ============================
ARG="${1:-}"

if [[ -z "$ARG" ]]; then
    echo "Usage: $0 clean"
    echo "       $0 <binaries_path>"
    exit 1
fi

# ============================
# Paths: scenarios live under this script dir; Simics project deploys one level up
# ============================
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SIMICS_PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# ============================
# Clean command
# ============================
if [[ "$ARG" == "clean" ]]; then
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

# ============================
# Validate binaries path
# ============================
BINARIES_PATH="$ARG"

if [[ ! -d "$BINARIES_PATH" ]]; then
    echo "[ERROR] Binaries path '$BINARIES_PATH' does not exist or is not a directory"
    exit 1
fi

# Convert BINARIES_PATH to absolute path
if [[ "$BINARIES_PATH" != /* ]]; then
    BINARIES_PATH="$(readlink -f "$BINARIES_PATH")"
fi
echo "[INFO] Binaries path: $BINARIES_PATH"

# ============================
# Set scenario and image paths
# ============================
SIMICS_SCENARIO="baremetal.simics"
BAREMETAL_ELF="$BINARIES_PATH/baremetal.elf"

echo "[INFO] Simics scenario: $SIMICS_SCENARIO"
echo "[INFO] Baremetal ELF: $BAREMETAL_ELF"

if [[ -f "$BAREMETAL_ELF" && -f "$SIMICS_SCENARIO" ]]; then
    echo "[INFO] Updating Simics script: $SIMICS_SCENARIO"
    sed -i \
        -e "s|^\$app_image_cpu0 *= *\"[^\"]*\"|\$app_image_cpu0 = \"$BAREMETAL_ELF\"|" \
        "$SIMICS_SCENARIO"
    echo "[INFO] Simics script updated successfully."
else
    echo "[WARN] Missing one or more required files:"
    [[ ! -f "$SIMICS_SCENARIO" ]] && echo "  - Simics scenario: $SIMICS_SCENARIO"
    [[ ! -f "$BAREMETAL_ELF" ]] && echo "  - Baremetal ELF: $BAREMETAL_ELF"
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
