#!/usr/bin/env bash
# software/zephyr/build.sh
#
# Sets up the Zephyr west workspace and ATF environment, then invokes
# west build which processes CMakeLists.txt (Zephyr app + ATF + QSPI JIC).
#
# Usage:
#   [CROSS_COMPILE=<prefix>] [ZEPHYR_MANIFEST_REPO=<url>] [ZEPHYR_MANIFEST_TAG=<tag>] \
#   [ATF_REPO=<url>] [ATF_TAG=<tag>] [ZEPHYR_PYTHON=<python3.12+>] ./build.sh
#
# Quartus Prime Pro must be on PATH. The FPGA hardware design must be compiled
# first (output_files/ddrless.sof must exist). Zephyr needs Python 3.12 or newer
# (ZEPHYR_PYTHON, else python3.13/3.12/python3 on PATH, else a standalone Python is
# downloaded into build/) and CMake 3.28 or newer (downloaded into build/ if the
# host CMake is older).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(realpath "${SCRIPT_DIR}/../..")"
BUILD_DIR="${SCRIPT_DIR}/build"
PATCHES_DIR="${SCRIPT_DIR}/patches"

# ARM GNU Toolchain (aarch64-none-elf, downloaded from vendor)
ARM_TOOLCHAIN="arm-gnu-toolchain-14.3.rel1-x86_64-aarch64-none-elf"
ARM_TOOLCHAIN_URL="https://developer.arm.com/-/media/Files/downloads/gnu/14.3.rel1/binrel/${ARM_TOOLCHAIN}.tar.xz"
ARM_TOOLCHAIN_DIR="${BUILD_DIR}/${ARM_TOOLCHAIN}"
ARM_TOOLCHAIN_DONE="${BUILD_DIR}/get-arm-toolchain.done"

# Minimum host tool versions required by the Zephyr tree
PYTHON_MIN_VERSION="3.12"
# Standalone CPython (python-build-standalone), downloaded only if no host Python is new enough
PYTHON_STANDALONE_VERSION="3.12.9"
PYTHON_STANDALONE_URL="https://github.com/astral-sh/python-build-standalone/releases/download/20250317/cpython-${PYTHON_STANDALONE_VERSION}+20250317-x86_64-unknown-linux-gnu-install_only.tar.gz"
PYTHON_DIR="${BUILD_DIR}/python-${PYTHON_STANDALONE_VERSION}"
CMAKE_MIN_VERSION="3.28"
CMAKE_VERSION_NUM="3.28.6"
CMAKE_URL="https://github.com/Kitware/CMake/releases/download/v${CMAKE_VERSION_NUM}/cmake-${CMAKE_VERSION_NUM}-linux-x86_64.tar.gz"
CMAKE_DIR="${BUILD_DIR}/cmake-${CMAKE_VERSION_NUM}-linux-x86_64"

# PIP proxy (mirrors yocto kas_build.sh pattern)
if [[ -n "${http_proxy:-}" ]]; then
    PIP_PROXY="--proxy ${http_proxy}"
else
    PIP_PROXY=""
fi
PIP_OPTS="${PIP_PROXY} --no-cache-dir --timeout 90 \
    --trusted-host pypi.org --trusted-host files.pythonhosted.org"

###############################################################################
# ARM toolchain download
###############################################################################
mkdir -p "${BUILD_DIR}"
if [[ ! -f "${ARM_TOOLCHAIN_DONE}" ]]; then
    echo "Downloading ARM toolchain ${ARM_TOOLCHAIN}..."
    cd "${BUILD_DIR}"
    wget -q "${ARM_TOOLCHAIN_URL}"
    tar -xf "${ARM_TOOLCHAIN}.tar.xz"
    rm -f "${ARM_TOOLCHAIN}.tar.xz"
    touch "${ARM_TOOLCHAIN_DONE}"
    echo "ARM toolchain ready."
fi

###############################################################################
# Cross-compile toolchain resolution
###############################################################################
if [[ -z "${CROSS_COMPILE:-}" ]]; then
    if [[ -d "${ARM_TOOLCHAIN_DIR}/bin" ]]; then
        export CROSS_COMPILE="${ARM_TOOLCHAIN_DIR}/bin/aarch64-none-elf-"
    elif command -v aarch64-none-elf-gcc &>/dev/null; then
        export CROSS_COMPILE="aarch64-none-elf-"
    elif command -v aarch64-none-linux-gnu-gcc &>/dev/null; then
        export CROSS_COMPILE="aarch64-none-linux-gnu-"
    else
        echo "ERROR: AArch64 cross-compiler not found." >&2
        echo "       Export CROSS_COMPILE=/path/to/toolchain/bin/aarch64-none-elf-" >&2
        exit 1
    fi
fi
echo "Using CROSS_COMPILE=${CROSS_COMPILE}"

if ! command -v quartus_pfg &>/dev/null; then
    echo "ERROR: quartus_pfg not found on PATH." >&2
    exit 1
fi

# version_ge <have> <want>: true when <have> >= <want>
version_ge() {
    [[ "$(printf '%s\n' "$2" "$1" | sort -V | head -n1)" == "$2" ]]
}

###############################################################################
# CMake (download a release into build/ when the host CMake is too old)
###############################################################################
_cmake_version="$(cmake --version 2>/dev/null | head -n1 | awk '{print $3}' || true)"
if [[ -z "${_cmake_version}" ]] || ! version_ge "${_cmake_version}" "${CMAKE_MIN_VERSION}"; then
    if [[ ! -x "${CMAKE_DIR}/bin/cmake" ]]; then
        if [[ "$(uname -m)" != "x86_64" ]]; then
            echo "ERROR: CMake ${CMAKE_MIN_VERSION}+ not found and no prebuilt download for $(uname -m)." >&2
            exit 1
        fi
        echo "Downloading CMake ${CMAKE_VERSION_NUM}..."
        wget -q -O "${CMAKE_DIR}.tar.gz" "${CMAKE_URL}"
        tar -xf "${CMAKE_DIR}.tar.gz" -C "${BUILD_DIR}"
        rm -f "${CMAKE_DIR}.tar.gz"
    fi
    export PATH="${CMAKE_DIR}/bin:${PATH}"
fi
echo "Using $(cmake --version | head -n1)"

SOF_PATH="${SOF_PATH:-${PROJECT_DIR}/output_files/ddrless.sof}"
if [[ ! -f "${SOF_PATH}" ]]; then
    echo "ERROR: SOF not found: ${SOF_PATH}" >&2
    echo "       Build the FPGA hardware design first." >&2
    exit 1
fi

###############################################################################
# Python venv (west and Zephyr pip requirements)
###############################################################################
VENV_DIR="${BUILD_DIR}/venv"
ZEPHYR_REQS_DONE="${BUILD_DIR}/zephyr_reqs_installed.done"

python_ok() {
    "$1" -c "import sys; sys.exit(sys.version_info < tuple(map(int, '${PYTHON_MIN_VERSION}'.split('.'))))" \
        2>/dev/null
}

if [[ -n "${ZEPHYR_PYTHON:-}" ]]; then
    PYTHON="${ZEPHYR_PYTHON}"
else
    PYTHON=""
    for _py in python3.13 python3.12 python3; do
        if command -v "${_py}" &>/dev/null && python_ok "${_py}"; then
            PYTHON="${_py}"
            break
        fi
    done
fi
if [[ -z "${PYTHON}" && -z "${ZEPHYR_PYTHON:-}" ]]; then
    # No suitable host Python: download a standalone CPython into build/.
    if [[ ! -x "${PYTHON_DIR}/bin/python3" ]]; then
        if [[ "$(uname -m)" != "x86_64" ]]; then
            echo "ERROR: Python ${PYTHON_MIN_VERSION}+ not found and no prebuilt download for $(uname -m)." >&2
            echo "       Set ZEPHYR_PYTHON=/path/to/python3.12 (or newer)." >&2
            exit 1
        fi
        echo "Python ${PYTHON_MIN_VERSION}+ not found; downloading standalone Python ${PYTHON_STANDALONE_VERSION}..."
        wget -q -O "${BUILD_DIR}/python-standalone.tar.gz" "${PYTHON_STANDALONE_URL}"
        rm -rf "${PYTHON_DIR}"
        mkdir -p "${PYTHON_DIR}"
        tar -xf "${BUILD_DIR}/python-standalone.tar.gz" -C "${PYTHON_DIR}" --strip-components=1
        rm -f "${BUILD_DIR}/python-standalone.tar.gz"
    fi
    PYTHON="${PYTHON_DIR}/bin/python3"
fi
if [[ -z "${PYTHON}" ]] || ! python_ok "${PYTHON}"; then
    echo "ERROR: Python ${PYTHON_MIN_VERSION} or newer is required by Zephyr." >&2
    echo "       Set ZEPHYR_PYTHON=/path/to/python3.12 (or newer)." >&2
    exit 1
fi
echo "Using Python: $(command -v "${PYTHON}") ($("${PYTHON}" --version 2>&1))"

# pip compiles packages that have no prebuilt wheel (e.g. tree-sitter-cmake)
# with the compiler Python was built with; the standalone build records clang.
# CC is passed to pip only: exporting it would leak into the ATF cross build.
PIP_ENV=()
PYTHON_CC="$("${PYTHON}" -c 'import sysconfig; print((sysconfig.get_config_var("CC") or "cc").split()[0])')"
if [[ -z "${CC:-}" ]] && ! command -v "${PYTHON_CC}" &>/dev/null; then
    for _cc in gcc cc; do
        if command -v "${_cc}" &>/dev/null; then
            PIP_ENV=("CC=${_cc}")
            echo "Python compiler '${PYTHON_CC}' not found; using CC=${_cc} for pip builds"
            break
        fi
    done
fi

pip_install() {
    # shellcheck disable=SC2086
    env ${PIP_ENV[@]+"${PIP_ENV[@]}"} "${VENV_DIR}/bin/pip" install ${PIP_OPTS} "$@"
}

# Recreate a venv left over from an older Python
if [[ -x "${VENV_DIR}/bin/python" ]] && ! python_ok "${VENV_DIR}/bin/python"; then
    echo "Recreating Python venv (Python ${PYTHON_MIN_VERSION}+ required)..."
    rm -rf "${VENV_DIR}" "${ZEPHYR_REQS_DONE}"
fi

if [[ ! -f "${VENV_DIR}/bin/west" ]]; then
    echo "Setting up Python venv for west..."
    "${PYTHON}" -m venv --system-site-packages "${VENV_DIR}"
    pip_install --upgrade pip
    pip_install west
    echo "west installed: $("${VENV_DIR}/bin/west" --version)"
fi
export PATH="${VENV_DIR}/bin:${PATH}"
WEST="${VENV_DIR}/bin/west"

###############################################################################
# Zephyr west workspace setup (one-time per manifest ref)
###############################################################################
ZEPHYR_WS="${BUILD_DIR}/zephyr-workspace"
ZEPHYR_MANIFEST_REPO="${ZEPHYR_MANIFEST_REPO:-https://github.com/altera-fpga/zephyr-socfpga.git}"
ZEPHYR_MANIFEST_TAG="${ZEPHYR_MANIFEST_TAG:-QPDS26.3.1_REL_BASELINE_PR}"
ATF_REPO="${ATF_REPO:-https://github.com/altera-fpga/arm-trusted-firmware.git}"
ATF_TAG="${ATF_TAG:-QPDS26.3.1_REL_BASELINE_PR}"
ZEPHYR_MANIFEST_REF="${ZEPHYR_MANIFEST_REPO} ${ZEPHYR_MANIFEST_TAG}"
ZEPHYR_MANIFEST_MARKER="${ZEPHYR_WS}/.manifest_ref"

if [[ -d "${ZEPHYR_WS}" ]]; then
    if [[ ! -f "${ZEPHYR_MANIFEST_MARKER}" ]] || [[ "$(cat "${ZEPHYR_MANIFEST_MARKER}")" != "${ZEPHYR_MANIFEST_REF}" ]]; then
        echo "Re-initializing Zephyr west workspace for ${ZEPHYR_MANIFEST_TAG}..."
        rm -rf "${ZEPHYR_WS}" "${ZEPHYR_REQS_DONE}"
    fi
fi

if [[ ! -d "${ZEPHYR_WS}/.west" ]]; then
    mkdir -p "${ZEPHYR_WS}"
    cd "${ZEPHYR_WS}"
    echo "Setting up Zephyr west workspace (this takes a while)..."
    "${WEST}" init -m "${ZEPHYR_MANIFEST_REPO}" --mr "${ZEPHYR_MANIFEST_TAG}"
    "${WEST}" update
    printf '%s\n' "${ZEPHYR_MANIFEST_REF}" > "${ZEPHYR_MANIFEST_MARKER}"
    echo "Zephyr workspace ready."
else
    echo "Zephyr workspace already exists — skipping west init/update."
fi

export ZEPHYR_BASE="${ZEPHYR_WS}/zephyr"

# Install Zephyr Python requirements into the venv (reruns
# whenever the venv is recreated by make clean or the workspace is re-initialized)
if [[ ! -f "${ZEPHYR_REQS_DONE}" ]]; then
    echo "Installing Zephyr Python requirements..."
    pip_install -r "${ZEPHYR_BASE}/scripts/requirements.txt"
    touch "${ZEPHYR_REQS_DONE}"
fi

###############################################################################
# Apply Zephyr OCRAM boot patch
###############################################################################
PATCH="${PATCHES_DIR}/zephyr_ocram_boot_cacheable.patch"

cd "${ZEPHYR_BASE}"
if git apply --reverse --check "${PATCH}" 2>/dev/null; then
    echo "Zephyr: ocram_boot patch already present."
elif git apply "${PATCH}"; then
    echo "Zephyr: ocram_boot patch applied."
else
    echo "ERROR: ocram_boot patch failed to apply to ${ZEPHYR_BASE}" >&2
    exit 1
fi

###############################################################################
# west build (invokes cmake on CMakeLists.txt with BOARD and ZEPHYR_BASE set)
###############################################################################
ZEPHYR_BUILD_DIR="${BUILD_DIR}/zephyr_build"

# Redirect Zephyr's cache
export XDG_CACHE_HOME="${BUILD_DIR}/cache"
mkdir -p "${XDG_CACHE_HOME}"

cd "${ZEPHYR_WS}"

ZEPHYR_TOOLCHAIN_VARIANT=cross-compile \
CROSS_COMPILE="${CROSS_COMPILE}" \
ZEPHYR_BASE="${ZEPHYR_BASE}" \
"${WEST}" build -b intel_socfpga_agilex5_socdk \
    "${SCRIPT_DIR}" \
    --build-dir "${ZEPHYR_BUILD_DIR}" \
    --pristine \
    -- \
    -G"Unix Makefiles" \
    -DCROSS_COMPILE="${CROSS_COMPILE}" \
    -DSOF_PATH="${SOF_PATH}" \
    -DATF_REPO="${ATF_REPO}" \
    -DATF_TAG="${ATF_TAG}"
