#!/bin/bash
set -e

###############################################################################
# Configuration
###############################################################################
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Secondary boot source: "qspi" (default) or "sd", from arg 1 or the
# BOOT_SOURCE_TYPE env var (the hps_baremetal_qspi/sd.mk targets pass it). It
# picks which example (CMakeLists_qspi/sd.txt) is staged and configured; each
# builds in its own build_<type>/ dir so QSPI and SD artifacts don't clash.
BOOT_SOURCE_TYPE="${1:-${BOOT_SOURCE_TYPE:-qspi}}"
BUILD_DIR="$SCRIPT_DIR/build_${BOOT_SOURCE_TYPE}"
if [ "$BOOT_SOURCE_TYPE" != "qspi" ] && [ "$BOOT_SOURCE_TYPE" != "sd" ]; then
    echo "ERROR: unknown boot source '$BOOT_SOURCE_TYPE' (expected: qspi, sd)"
    exit 1
fi

# Tools not found on the host are downloaded from their open-source releases
# into this directory on first use: Arm GNU Toolchain (gcc-arm/) and CMake
# (cmake-linux/). Set TOOLCHAIN_BIN to use a specific AArch64 GCC instead.
CROSS_COMPILE_VERSION_NUM=14.3.rel1
CROSS_COMPILE_URL=https://developer.arm.com/-/media/Files/downloads/gnu/$CROSS_COMPILE_VERSION_NUM/binrel/arm-gnu-toolchain-$CROSS_COMPILE_VERSION_NUM-x86_64-aarch64-none-linux-gnu.tar.xz
CMAKE_MIN_VERSION=3.14
CMAKE_VERSION_NUM=3.28.6
CMAKE_URL=https://github.com/Kitware/CMake/releases/download/v$CMAKE_VERSION_NUM/cmake-$CMAKE_VERSION_NUM-linux-x86_64.tar.gz

###############################################################################
# Build Process
###############################################################################

# Download a release tarball and unpack it as $SCRIPT_DIR/<dest>.
fetch_tool() {
    local url="$1" dest="$SCRIPT_DIR/$2"
    local tarball="$SCRIPT_DIR/${url##*/}"
    local top="${url##*/}"; top="$SCRIPT_DIR/${top%.tar.*}"
    if [ "$(uname -m)" != "x86_64" ]; then
        echo "ERROR: no prebuilt $2 download for $(uname -m) hosts; install it and add it to PATH."
        exit 1
    fi
    echo ">>> Downloading $url"
    wget --tries=5 --waitretry=10 --retry-connrefused -O "$tarball" "$url"
    rm -rf "$top" "$dest"
    tar xf "$tarball" -C "$SCRIPT_DIR"
    rm -f "$tarball"
    mv "$top" "$dest"
}

if [ -n "${TOOLCHAIN_BIN:-}" ]; then
    if [ ! -d "$TOOLCHAIN_BIN" ]; then
        echo "ERROR: toolchain directory '$TOOLCHAIN_BIN' does not exist."
        exit 1
    fi
    export PATH="$TOOLCHAIN_BIN:$PATH"
fi
if ! command -v aarch64-none-linux-gnu-gcc &>/dev/null && ! command -v aarch64-none-elf-gcc &>/dev/null; then
    [ -x "$SCRIPT_DIR/gcc-arm/bin/aarch64-none-linux-gnu-gcc" ] || fetch_tool "$CROSS_COMPILE_URL" gcc-arm
    export PATH="$SCRIPT_DIR/gcc-arm/bin:$PATH"
fi

_cmake_version="$(cmake --version 2>/dev/null | head -n1 | awk '{print $3}')"
if [ -z "$_cmake_version" ] || \
   [ "$(printf '%s\n' "$CMAKE_MIN_VERSION" "$_cmake_version" | sort -V | head -n1)" != "$CMAKE_MIN_VERSION" ]; then
    [ -x "$SCRIPT_DIR/cmake-linux/bin/cmake" ] || fetch_tool "$CMAKE_URL" cmake-linux
    export PATH="$SCRIPT_DIR/cmake-linux/bin:$PATH"
fi

echo "==========================================================================="
echo " Building: Agilex5 HPS Baremetal (DDR) - boot source: $BOOT_SOURCE_TYPE"
echo "==========================================================================="

# FPGA SOF used to assemble the boot image. The SOF name is owned by the
# makefile (passed as SOF_PATH); nothing board-specific is hardcoded
# here. If SOF_PATH is unset, auto-detect the single design SOF in output_files.
if [ -z "${SOF_PATH:-}" ]; then
    _cands=$(ls "$SCRIPT_DIR/../../../output_files/"*.sof 2>/dev/null | grep -v '_hps_debug\.sof$' || true)
    if [ -n "$_cands" ] && [ "$(echo "$_cands" | wc -l)" -eq 1 ]; then
        SOF_PATH="$_cands"
    fi
fi
# Base SOF for the SD FSBL SOF (programmed over JTAG to boot from SD). Defaults
# to the hps_debug variant of SOF_PATH; override with HPS_DEBUG_SOF.
HPS_DEBUG_SOF="${HPS_DEBUG_SOF:-${SOF_PATH%.sof}_hps_debug.sof}"
FPGA_BINARIES_DIR="$BUILD_DIR/fpga_binaries"

# Cross toolchain for CMake. FetchContent_MakeAvailable runs the baremetal
# library's CMake during configure, so the compiler must be set on the command
# line below (mirroring the repo's bm_toolchain.cmake: compiler, BM_CROSS_PREFIX
# for the ATF/fiptool cross build, and CMAKE_SIZE).
BM_GCC="$(command -v aarch64-none-linux-gnu-gcc || command -v aarch64-none-elf-gcc || true)"
if [ -z "$BM_GCC" ]; then
    echo "ERROR: no AArch64 GCC (aarch64-none-linux-gnu-gcc / aarch64-none-elf-gcc) on PATH."
    exit 1
fi
BM_GCC_DIR="$(dirname "$BM_GCC")"
BM_PREFIX="$(basename "$BM_GCC")"; BM_PREFIX="${BM_PREFIX%-gcc}"

# Stage the selected example as CMakeLists.txt (what `cmake -S` expects) and
# configure from the build dir; EXAMPLE_ROOT points CMake back at main.c. Drop
# any stale cache so overrides don't require hand-editing CMakeCache.txt.
CMAKE_SRC="$SCRIPT_DIR/CMakeLists_${BOOT_SOURCE_TYPE}.txt"
if [ ! -f "$CMAKE_SRC" ]; then
    echo "ERROR: $CMAKE_SRC not found for boot source '$BOOT_SOURCE_TYPE'."
    exit 1
fi
echo ">>> Configuring CMake build system"
mkdir -p "$BUILD_DIR"
cp -f "$CMAKE_SRC" "$BUILD_DIR/CMakeLists.txt"
rm -f "$BUILD_DIR/CMakeCache.txt"
cmake -S "$BUILD_DIR" -B "$BUILD_DIR" -G "Unix Makefiles" \
    -DPLAT=agilex5 \
    -DBUILD_MODE=DDR \
    -DEXAMPLE_ROOT="$SCRIPT_DIR" \
    -DCMAKE_SYSTEM_NAME=Generic \
    -DCMAKE_C_COMPILER="$BM_GCC" \
    -DCMAKE_ASM_COMPILER="$BM_GCC" \
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
    -DBM_CROSS_PREFIX="${BM_PREFIX}-" \
    -DCMAKE_SIZE="${BM_GCC_DIR}/${BM_PREFIX}-size" \
    -DCMAKE_BUILD_TYPE=Release

# Build the application + ATF (bl2/bl31), bl2.hex and fip.bin (BL31 + app .bin),
# all driven by CMake.
echo ">>> Building hps_baremetal (ATF + app + FIP)"
cmake --build "$BUILD_DIR" -j"$(nproc)"

# Remove boot images from a previous run so a skipped step below can't leave
# stale outputs for the Makefile to copy out.
rm -f "$BUILD_DIR/hps_baremetal.hps.sd.img" \
      "$BUILD_DIR/sd_binaries/fsbl_sd.sof"

if [ "$BOOT_SOURCE_TYPE" = "qspi" ]; then
    # -------------------------------------------------------------------------
    # QSPI boot images: bl2.hex (HPS FSBL to embed into the SOF) and fip.bin
    # (BL31 + application), built by CMake above.
    # -------------------------------------------------------------------------
    echo ">>> QSPI boot images: $FPGA_BINARIES_DIR/bl2.hex, $FPGA_BINARIES_DIR/fip.bin"
else
    # -------------------------------------------------------------------------
    # SD card image (+ SD FSBL SOF). Uses the SD-variant ATF (generate-sd-fip);
    # the image is written with python3.
    # -------------------------------------------------------------------------
    SD_BINARIES_DIR="$BUILD_DIR/sd_binaries"
    SD_IMAGE="$BUILD_DIR/hps_baremetal.hps.sd.img"

    # Same layout as the baremetal repo make_sdimage.sh -p: MBR with FAT (0x0b),
    # Linux (0x83) and A2 partitions, and fip.bin raw at the start of A2.
    write_sd_image() {
        python3 - "$1" "$2" "${SD_SIZE:-128M}" "${A2_SIZE:-1}" <<'PYEOF'
import os
import struct
import sys

fip, out, size, a2_mb = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
units = {"K": 1 << 10, "M": 1 << 20, "G": 1 << 30}
if size[-1:] not in units or not 1 <= a2_mb <= 256:
    sys.exit("write_sd_image: invalid SD_SIZE '%s' or A2_SIZE '%d'" % (size, a2_mb))
image = int(size[:-1]) * units[size[-1]]
mib, sector = 1 << 20, 512
a2_off = a2_size = a2_mb * mib
rfs_off, rfs_size = a2_off + a2_size + 5 * mib, image * 50 // 100
fat_off, fat_size = rfs_off + rfs_size + 5 * mib, image * 40 // 100
with open(fip, "rb") as f:
    data = f.read()
if len(data) > a2_size:
    sys.exit("write_sd_image: fip.bin does not fit in the A2 partition")

def chs(lba):
    cyl, rem = divmod(lba, 255 * 63)
    if cyl > 1023:
        return b"\xfe\xff\xff"
    head, sec = divmod(rem, 63)
    return bytes([head, ((cyl >> 2) & 0xC0) | (sec + 1), cyl & 0xFF])

def entry(ptype, off, length):
    first = off // sector
    last = (off + length) // 1024 * 1024 // sector - 1
    return (b"\x00" + chs(first) + bytes([ptype]) + chs(last) +
            struct.pack("<II", first, last - first + 1))

mbr = bytearray(512)
mbr[440:444] = os.urandom(4)
mbr[446:494] = (entry(0x0B, fat_off, fat_size) + entry(0x83, rfs_off, rfs_size) +
                entry(0xA2, a2_off, a2_size))
mbr[510:512] = b"\x55\xaa"
with open(out, "wb") as f:
    f.truncate(image)
    f.write(mbr)
    f.seek(a2_off)
    f.write(data)
PYEOF
    }

    if command -v python3 &>/dev/null; then
        # Build the SD-variant ATF + SD fip.bin (also produces sd_binaries/bl2.hex).
        echo ">>> Building SD ATF + FIP"
        cmake --build "$BUILD_DIR" --target generate-sd-fip -j"$(nproc)"

        echo ">>> Generating SD card image"
        write_sd_image "$SD_BINARIES_DIR/fip.bin" "$SD_IMAGE"
        echo ">>> SD image: $SD_IMAGE"

        # Assemble the SD FSBL SOF: embed the SD bl2.hex into the SOF as the HPS
        # FSBL (program this over JTAG to boot baremetal from SD). Prefer the
        # hps_debug SOF as the base; fall back to the plain design SOF.
        if [ -f "$HPS_DEBUG_SOF" ]; then
            FSBL_BASE_SOF="$HPS_DEBUG_SOF"
        elif [ -f "$SOF_PATH" ]; then
            FSBL_BASE_SOF="$SOF_PATH"
        else
            FSBL_BASE_SOF=""
        fi
        if [ -n "$FSBL_BASE_SOF" ]; then
            if command -v quartus_pfg &>/dev/null; then
                echo ">>> Generating SD FSBL SOF (base: $(basename "$FSBL_BASE_SOF"))"
                mkdir -p "$SD_BINARIES_DIR"
                ( cd "$SD_BINARIES_DIR" && \
                  quartus_pfg -c -o hps_path="$SD_BINARIES_DIR/bl2.hex" "$FSBL_BASE_SOF" fsbl_sd.sof )
            else
                echo "WARNING: quartus_pfg not found; skipping SD FSBL SOF generation."
            fi
        fi
    else
        echo "WARNING: python3 not found; skipping SD image generation."
    fi
fi

echo ""
echo "==========================================================================="
echo " Agilex5 HPS Baremetal (DDR) build complete! (boot source: $BOOT_SOURCE_TYPE)"
echo "==========================================================================="
