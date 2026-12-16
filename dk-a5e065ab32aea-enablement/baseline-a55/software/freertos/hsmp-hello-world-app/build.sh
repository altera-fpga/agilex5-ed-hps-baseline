#!/bin/bash
set -e

###############################################################################
# Configuration
###############################################################################
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_FOLDER="$(realpath "$SCRIPT_DIR/../../..")"
FREERTOS_TOP_FOLDER="$PROJECT_FOLDER/software/freertos"
HSMP_HELLO_WORLD_FOLDER="$FREERTOS_TOP_FOLDER/hsmp-hello-world-app"

CMAKE_COMMAND=cmake
ARM_TOOLCHAIN="arm-gnu-toolchain-14.3.rel1-x86_64-aarch64-none-elf"
# Preinstalled bare-metal toolchain. Override with AARCH64_TOOLCHAINPATH.
AARCH64_TOOLCHAINPATH="${AARCH64_TOOLCHAINPATH:-/p/psg/swip/w/sadeemsx/km_rtos/toolchain}"
ARM_TOOLCHAIN_BIN="${AARCH64_TOOLCHAINPATH}/${ARM_TOOLCHAIN}/bin"
PFG_FILE="$FREERTOS_TOP_FOLDER/qspi_flash_image_agilex5_boot.pfg"
SOF_PATH="$PROJECT_FOLDER/output_files/baseline_a55.sof"

###############################################################################
# Build Process
###############################################################################

BUILD_ROOT="$HSMP_HELLO_WORLD_FOLDER/build"

# ATF uses $CC when it is set, ahead of CROSS_COMPILE=aarch64-none-elf-.
# A leftover CC=aarch64-none-linux-gnu-gcc makes the ATF build look for a
# compiler this toolchain does not provide.
unset CC CXX CPP AS AR LD OC OD

if [ ! -x "$ARM_TOOLCHAIN_BIN/aarch64-none-elf-gcc" ]; then
    ARM_TOOLCHAIN_BIN="$FREERTOS_TOP_FOLDER/$ARM_TOOLCHAIN/bin"
    GET_ARM_TOOLCHAIN_DONE="$FREERTOS_TOP_FOLDER/get-arm-toolchain.done"
    if [ ! -f "$GET_ARM_TOOLCHAIN_DONE" ]; then
        echo ">>> Downloading ARM toolchain $ARM_TOOLCHAIN"
        cd "$FREERTOS_TOP_FOLDER"
        wget "https://developer.arm.com/-/media/Files/downloads/gnu/14.3.rel1/binrel/${ARM_TOOLCHAIN}.tar.xz"
        tar -xvf "${ARM_TOOLCHAIN}.tar.xz"
        rm -f "${ARM_TOOLCHAIN}.tar.xz"
        touch "$GET_ARM_TOOLCHAIN_DONE"
    fi
fi

if [ ! -x "$ARM_TOOLCHAIN_BIN/aarch64-none-elf-gcc" ]; then
    echo "ERROR: ARM toolchain not found at $ARM_TOOLCHAIN_BIN"
    exit 1
fi

echo ">>> Using ARM toolchain $ARM_TOOLCHAIN_BIN"

echo "==========================================================================="
echo " Building: FreeRTOS HSMP Hello World"
echo "==========================================================================="

build_variant()
{
    local mode="$1"
    local mode_lower="${mode,,}"
    local build_folder="$BUILD_ROOT/$mode_lower"
    local fpga_binaries_dir="$build_folder/fpga_binaries"

    echo "==========================================================================="
    echo " Building FreeRTOS $mode variant"
    echo "==========================================================================="

    PATH="$(realpath "$ARM_TOOLCHAIN_BIN"):$PATH" \
        "$CMAKE_COMMAND" -S "$HSMP_HELLO_WORLD_FOLDER" -B "$build_folder" -G "Unix Makefiles" \
        -DCMAKE_BUILD_TYPE=Debug \
        -DMULTICORE_MODE="$mode"

    # Build ATF (bl2/bl31), bl2.hex, hsmp_hello_world.bin, and fip.bin.
    PATH="$(realpath "$ARM_TOOLCHAIN_BIN"):$PATH" \
        "$CMAKE_COMMAND" --build "$build_folder"

    echo ">>> Copying SOF for $mode hello-world"
    mkdir -p "$fpga_binaries_dir"
    cp -f "$SOF_PATH" "$fpga_binaries_dir/baseline_a55.sof"

    echo ">>> Generating FSBL SOF for $mode hello-world"
    cd "$fpga_binaries_dir"
    quartus_pfg -c -o hps_path="$fpga_binaries_dir/bl2.hex" baseline_a55.sof fsbl.sof

    echo ">>> Generating core.rbf for $mode hello-world"
    quartus_pfg -c fsbl.sof ghrd.rbf -o hps=ON -o hps_path="$fpga_binaries_dir/bl2.hex"

    echo ">>> Generating RBF with size header for $mode hello-world"
    local rbf_size
    rbf_size=$(stat -c%s "$fpga_binaries_dir/ghrd.core.rbf")
    python3 -c "import sys;sys.stdout.buffer.write(($rbf_size).to_bytes(4, byteorder='little'))" \
        | cat - "$fpga_binaries_dir/ghrd.core.rbf" > "$fpga_binaries_dir/ghrd.core_size.rbf"

    echo ">>> Generating JIC for $mode hello-world"
    cp -f "$PFG_FILE" .
    quartus_pfg -c qspi_flash_image_agilex5_boot.pfg

    if [ "$mode" = "HSMP" ]; then
        cp -f "$fpga_binaries_dir/qspi_image.jic" "$HSMP_HELLO_WORLD_FOLDER/hsmp_hello_world.hps.jic"
    fi

    echo ">>> $mode hello-world build complete"
    echo ""
}

# The internal two-core SMP image is the compatibility baseline for the board
# regression. The four-core HSMP image is the public example artifact.
build_variant SMP
build_variant HSMP

touch "$BUILD_ROOT/build.done"

echo "==========================================================================="
echo " FreeRTOS HSMP Hello World build complete!"
echo "==========================================================================="
