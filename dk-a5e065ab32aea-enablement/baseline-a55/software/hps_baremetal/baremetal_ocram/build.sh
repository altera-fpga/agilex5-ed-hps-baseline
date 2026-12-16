#!/bin/bash
set -e

###############################################################################
# Configuration
###############################################################################
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$SCRIPT_DIR/build"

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
echo " Building: Agilex5 HPS Baremetal (OCRAM)"
echo "==========================================================================="

# Configure the build. The cross-compile setup is defined inline in
# CMakeLists.txt, so a single CMake configure is sufficient. FetchContent
# downloads the baremetal library during this step.
echo ">>> Configuring CMake build system"
cmake -S "$SCRIPT_DIR" -B "$BUILD_DIR" -G "Unix Makefiles" \
    -DPLAT=agilex5 \
    -DBUILD_MODE=OCRAM

# Build
echo ">>> Building hps_baremetal"
cmake --build "$BUILD_DIR" -j"$(nproc)"

echo ""
echo "==========================================================================="
echo " Agilex5 HPS Baremetal (OCRAM) build complete!"
echo "==========================================================================="
