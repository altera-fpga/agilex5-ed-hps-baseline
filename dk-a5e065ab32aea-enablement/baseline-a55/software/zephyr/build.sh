#!/usr/bin/env bash
# Copyright (c) 2026 Altera Corporation
# SPDX-License-Identifier: Apache-2.0
#
# Build ATF BL2/BL31 and Zephyr software artifacts.
#   ./build.sh --init
#   ./build.sh                     # BOOT=sd (default)
#   ./build.sh --boot=sd|qspi
# West workspace root is the parent software/ directory (zephyrproject/, modules/,
# bootloader/). This folder is the west manifest (west.yml).
# Outputs: bl2.bin/hex, bl31.bin, zephyr.bin/elf, fip.bin, and (SD) sdcard.img.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# West workspace root = software/ (parent of this design folder).
WORKSPACE_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
WORKSPACE="${WORKSPACE_DIR}"
OUTPUT_DIR="${SCRIPT_DIR}/output_files"
GENERATED_LIST="${OUTPUT_DIR}/.gsrd_generated"
VENV="${SCRIPT_DIR}/.venv"
ZEPHYR_SRC="${WORKSPACE_DIR}/zephyrproject/zephyr"
ATF_SRC="${WORKSPACE_DIR}/bootloader/tf-a"
# Imported from Zephyr west.yml (name-allowlist); default path modules/fs/fatfs.
FATFS_SRC="${WORKSPACE_DIR}/modules/fs/fatfs"
INIT_STAMP="${WORKSPACE_DIR}/.west/.gsrd_init_stamp"
JOBS="${JOBS:-$(nproc)}"
ACTION="build"

# -----------------------------------------------------------------------------
# Tool path resolution (cmdline > local.env > env > auto > default).
# -----------------------------------------------------------------------------
# shellcheck disable=SC2034

_gsrd_expand_path() {
	local raw="$1" expanded
	[[ -n "${raw}" ]] || { echo ""; return 0; }
	# shellcheck disable=SC2088
	expanded="${raw/#\~/${HOME}}"
	if command -v envsubst >/dev/null 2>&1; then
		expanded="$(printf '%s' "${expanded}" | envsubst)"
	fi
	if [[ "${expanded}" != /* ]]; then
		expanded="$(cd "${SCRIPT_DIR}" && realpath -m "${expanded}")"
	else
		expanded="$(realpath -m "${expanded}")"
	fi
	printf '%s' "${expanded}"
}

_gsrd_local_env_value() {
	local key="$1" line val=""
	[[ -f "${SCRIPT_DIR}/local.env" ]] || { echo ""; return 0; }
	line="$(grep -E "^[[:space:]]*${key}=" "${SCRIPT_DIR}/local.env" 2>/dev/null | head -1 || true)"
	[[ -n "${line}" ]] || { echo ""; return 0; }
	val="${line#*=}"
	val="${val#\"}"
	val="${val%\"}"
	val="${val#\'}"
	val="${val%\'}"
	printf '%s' "${val}"
}

# Args: NAME default_value auto_fn (optional)
_gsrd_resolve_one() {
	local name="$1" default="${2:-}" auto_fn="${3:-}"
	local gsrd_var="GSRD_${name}"
	local cmdline_val="${!gsrd_var:-}"
	local local_val env_val auto_val final="" src=""

	local_val="$(_gsrd_local_env_value "${name}")"
	local env_holder="_GSRD_ENV_${name}"
	env_val="${!env_holder:-}"
	if [[ -z "${env_val}" ]]; then
		env_val="${!name:-}"
	fi

	if [[ -n "${cmdline_val}" ]]; then
		final="${cmdline_val}"; src="cmdline"
	elif [[ -n "${local_val}" ]]; then
		final="${local_val}"; src="local.env"
	elif [[ -n "${env_val}" ]]; then
		final="${env_val}"; src="env"
	elif [[ -n "${auto_fn}" ]] && declare -f "${auto_fn}" >/dev/null; then
		auto_val="$("${auto_fn}" || true)"
		if [[ -n "${auto_val}" ]]; then
			final="${auto_val}"; src="auto"
		fi
	fi
	if [[ -z "${final}" && -n "${default}" ]]; then
		final="${default}"; src="default"
	fi
	if [[ -n "${final}" && "${name}" != "CROSS_COMPILE" && "${name}" != "PYTHON" ]]; then
		final="$(_gsrd_expand_path "${final}")"
	elif [[ -n "${final}" && "${name}" == "PYTHON" ]]; then
		if [[ "${final}" == /* || "${final}" == ./* || "${final}" == ~* ]]; then
			final="$(_gsrd_expand_path "${final}")"
		fi
	fi
	printf -v "${name}" '%s' "${final}"
	printf -v "PATH_SRC_${name}" '%s' "${src:-unset}"
	export "${name}"
}

resolve_tool_paths() {
	_gsrd_resolve_one ZEPHYR_SDK_INSTALL_DIR "" ""
	_gsrd_resolve_one ATF_TOOLCHAIN_DIR "" ""
	_gsrd_resolve_one TOOLCHAIN_CACHE "${SCRIPT_DIR}/.toolchain" ""
	_gsrd_resolve_one RYO_DIR "" ""
	_gsrd_resolve_one PYTHON "python3" ""
	_gsrd_resolve_one CROSS_COMPILE "aarch64-none-linux-gnu-" ""
}

# Snapshot environment tool paths before local.env so resolve order is:
# cmdline > local.env > env > auto > default.
_GSRD_ENV_ZEPHYR_SDK_INSTALL_DIR="${ZEPHYR_SDK_INSTALL_DIR:-}"
_GSRD_ENV_ATF_TOOLCHAIN_DIR="${ATF_TOOLCHAIN_DIR:-}"
_GSRD_ENV_TOOLCHAIN_CACHE="${TOOLCHAIN_CACHE:-}"
_GSRD_ENV_RYO_DIR="${RYO_DIR:-}"
_GSRD_ENV_PYTHON="${PYTHON:-}"
_GSRD_ENV_CROSS_COMPILE="${CROSS_COMPILE:-}"
export _GSRD_ENV_ZEPHYR_SDK_INSTALL_DIR _GSRD_ENV_ATF_TOOLCHAIN_DIR _GSRD_ENV_TOOLCHAIN_CACHE
export _GSRD_ENV_RYO_DIR _GSRD_ENV_PYTHON _GSRD_ENV_CROSS_COMPILE

# Site settings live in local.env (optional). Missing file is OK.
# Path keys are re-resolved later via resolve_tool_paths.
if [[ -f "${SCRIPT_DIR}/local.env" ]]; then
	# shellcheck disable=SC1091
	set -a
	. "${SCRIPT_DIR}/local.env"
	set +a
fi
# A site-packages path in local.env can ship its own argparse.py, which breaks west.
unset PYTHONPATH

# BOARD and application directory are fixed for this FPGA design.
unset SOC BOARD 2>/dev/null || true

# Tool locations filled by resolve_tool_paths after env / GSRD_* apply.
# Placeholders until then so set -u is safe.
CROSS_COMPILE="${CROSS_COMPILE:-}"
ATF_TOOLCHAIN_DIR="${ATF_TOOLCHAIN_DIR:-}"
ZEPHYR_SDK_INSTALL_DIR="${ZEPHYR_SDK_INSTALL_DIR:-}"
TOOLCHAIN_CACHE="${TOOLCHAIN_CACHE:-}"
RYO_DIR="${RYO_DIR:-}"
PYTHON="${PYTHON:-}"

# Fixed for baseline-a55 on the Agilex 5 E-Series DevKit.
BOARD="intel_socfpga_agilex5_socdk"
# Boot source: --boot / BOOT / BOOT_MODE (default sd).
BOOT_MODE="${BOOT:-${BOOT_MODE:-sd}}"
# Always build the custom application under app/.
APP="custom"
APP_DIR="${SCRIPT_DIR}/app"
# Design soft IP: snippet -S baseline-a55 → boards/custom_baseline_a55.overlay
# Application Kconfig: app/prj.conf.
SNIPPET="baseline-a55"
DESIGN_OVERLAY="${SCRIPT_DIR}/boards/custom_baseline_a55.overlay"
APP_BOARD_OVERLAY="${SCRIPT_DIR}/app/boards/${BOARD}.overlay"
PRISTINE="${PRISTINE:-auto}"
PRELOADED_BL33_BASE="${PRELOADED_BL33_BASE:-0x80100000}"
# SD image size in GB (converted to MB for make_sd_image.sh).
SD_CARD_SIZE_GB="${SD_CARD_SIZE_GB:-1}"

export CROSS_COMPILE ATF_TOOLCHAIN_DIR ZEPHYR_SDK_INSTALL_DIR RYO_DIR PYTHON

# Track generated output_files entries for make clean (no wildcards).
record_output() {
	local path="$1" base
	base="$(basename "${path}")"
	mkdir -p "${OUTPUT_DIR}"
	touch "${GENERATED_LIST}"
	if ! grep -qxF "${base}" "${GENERATED_LIST}" 2>/dev/null; then
		echo "${base}" >> "${GENERATED_LIST}"
	fi
}

use_west() {
	# shellcheck disable=SC1091
	source "${VENV}/bin/activate"
}

# Hash inputs that force a west update / re-init when they change.
# Includes west.yml and Zephyr requirements.
gsrd_init_stamp_payload() {
	# Manifest lives in this design folder (WORKSPACE_DIR/zephyr).
	local manifest="${SCRIPT_DIR}/west.yml"
	{
		echo "manifest=$(file_sha256 "${manifest}")"
		echo "manifest_path=${manifest}"
		if [[ -f "${ZEPHYR_SRC}/scripts/requirements-base.txt" ]]; then
			echo "requirements=$(file_sha256 "${ZEPHYR_SRC}/scripts/requirements-base.txt")"
		else
			echo "requirements=missing"
		fi
		# Expected revisions come from west.yml. Live SHAs are recorded in
		# .atf_stamp / scm.txt after update so a second make stays a no-op.
		echo "manifest_mtime=$(stat -c %Y "${manifest}" 2>/dev/null || echo 0)"
	} | if command -v sha256sum >/dev/null 2>&1; then
		sha256sum | awk '{print $1}'
	else
		"${PYTHON}" -c 'import hashlib,sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())'
	fi
}

write_init_stamp() {
	mkdir -p "$(dirname "${INIT_STAMP}")"
	gsrd_init_stamp_payload > "${INIT_STAMP}"
}

init_stamp_current() {
	[[ -f "${INIT_STAMP}" ]] || return 1
	local want
	want="$(gsrd_init_stamp_payload)"
	[[ "$(cat "${INIT_STAMP}")" == "${want}" ]]
}

# west init/update + toolchains when missing or stamp stale. Fast no-op otherwise.
ensure_init() {
	local need=0
	if [[ ! -x "${VENV}/bin/west" ]]; then
		need=1
	elif [[ ! -d "${WORKSPACE_DIR}/.west" ]]; then
		need=1
	elif [[ ! -d "${ZEPHYR_SRC}" || ! -f "${ATF_SRC}/Makefile" ]]; then
		need=1
	elif ! init_stamp_current; then
		need=1
	fi
	if [[ "${need}" -eq 0 ]]; then
		echo "ensure_init: up to date (stamp ${INIT_STAMP})"
		return 0
	fi
	echo "ensure_init: running west init/update (missing trees or stale stamp)"
	init_workspace
	write_init_stamp
}

# Pin Make for ATF so nested `make sd` does not inject an older MAKE= / jobserver.
GSRD_MAKE="${GSRD_MAKE:-}"

# Downloaded Arm and Zephyr SDK archives are Linux x86_64 builds.
need_linux_x86_64() {
	if [[ "$(uname -s)" == "Linux" && "$(uname -m)" == "x86_64" ]]; then
		return 0
	fi
	echo "ERROR: automatic toolchain download is provided for Linux x86_64." >&2
	echo "       This host is $(uname -s) $(uname -m)." >&2
	echo "       Set ATF_TOOLCHAIN_DIR= and ZEPHYR_SDK_INSTALL_DIR= on the make command line." >&2
	exit 1
}

# west build needs ninja. Install it in the virtualenv if PATH has none.
ensure_ninja() {
	if ! command -v ninja >/dev/null 2>&1; then
		"${VENV}/bin/python" -m pip install ninja
	fi
}

print_resolved() {
	echo "Build settings:"
	echo "  ATF_SRC=${ATF_SRC}"
	echo "  BOOT_MODE=${BOOT_MODE}  BOARD=${BOARD}  APP_DIR=${APP_DIR}"
	echo "  SNIPPET=${SNIPPET}"
	echo "  DESIGN_OVERLAY=${DESIGN_OVERLAY}"
	echo "  PRISTINE=${PRISTINE}"
	echo "  PRELOADED_BL33_BASE=${PRELOADED_BL33_BASE}"
	echo "  Sources: west.yml (Zephyr, ATF, fatfs)"
}

file_sha256() {
	local f="$1"
	if [[ ! -f "${f}" ]]; then
		echo ""
		return 0
	fi
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "${f}" | awk '{print $1}'
	else
		"${PYTHON}" - "${f}" <<'PY'
import hashlib, sys
h = hashlib.sha256()
with open(sys.argv[1], "rb") as fh:
    for chunk in iter(lambda: fh.read(1 << 20), b""):
        h.update(chunk)
print(h.hexdigest())
PY
	fi
}

check_design_snippet() {
	local snippet_yml="${SCRIPT_DIR}/snippets/${SNIPPET}/snippet.yml"
	if [[ ! -f "${snippet_yml}" ]]; then
		echo "ERROR: snippet not found: ${snippet_yml}" >&2
		exit 1
	fi
	if [[ ! -f "${DESIGN_OVERLAY}" ]]; then
		echo "ERROR: design overlay not found: ${DESIGN_OVERLAY}" >&2
		exit 1
	fi
	if [[ ! -f "${APP_BOARD_OVERLAY}" ]]; then
		echo "ERROR: app board overlay not found: ${APP_BOARD_OVERLAY}" >&2
		exit 1
	fi
	echo "Devicetree snippet: -S ${SNIPPET} (${DESIGN_OVERLAY})"
	echo "App board overlay: ${APP_BOARD_OVERLAY}"
}

apply_patches() {
	local tree="${1}" dir="${2}" patch
	[[ -d "${dir}" ]] || return 0
	shopt -s nullglob
	local patches=("${dir}"/*.patch)
	shopt -u nullglob
	[[ ${#patches[@]} -eq 0 ]] && return 0
	echo "Applying patches from ${dir}..."
	for patch in "${patches[@]}"; do
		if git -C "${tree}" apply --reverse --check "${patch}" >/dev/null 2>&1; then
			echo "  already applied: $(basename "${patch}")"
		elif git -C "${tree}" apply --check "${patch}"; then
			git -C "${tree}" apply "${patch}"
			echo "  applied: $(basename "${patch}")"
		else
			echo "ERROR: ${patch} does not apply to ${tree}" >&2
			exit 1
		fi
	done
}

# Download <url> to <dest>.
fetch_download() {
	local url="$1" dest="$2"
	if ! command -v xz >/dev/null 2>&1; then
		echo "ERROR: xz is required to unpack toolchain archives." >&2
		exit 1
	fi
	echo "Downloading ${url}"
	if command -v curl >/dev/null 2>&1; then
		curl -fL --retry 3 -o "${dest}.part" "${url}"
	elif command -v wget >/dev/null 2>&1; then
		wget --tries=3 -O "${dest}.part" "${url}"
	else
		echo "ERROR: curl or wget is needed to download ${url}" >&2
		exit 1
	fi
	mv "${dest}.part" "${dest}"
}

# Pinned ATF toolchain auto-download (version + URL). Bump both together.
# Used only when ATF_TOOLCHAIN_DIR is empty and the compiler is not on PATH.
# Zephyr SDK is installed via `west sdk install` from ${ZEPHYR_SRC}/SDK_VERSION.

# Arm GNU toolchain for ATF (CROSS_COMPILE=aarch64-none-linux-gnu-)
ATF_TC_VERSION="14.3.rel1"
ATF_TC_NAME="arm-gnu-toolchain-${ATF_TC_VERSION}-x86_64-aarch64-none-linux-gnu"
ATF_TC_URL="https://developer.arm.com/-/media/Files/downloads/gnu/${ATF_TC_VERSION}/binrel/${ATF_TC_NAME}.tar.xz"

# After auto-download into TOOLCHAIN_CACHE, set ATF_TOOLCHAIN_DIR to that tree
# and put its bin/ on PATH for the rest of the build.
ensure_atf_toolchain() {
	if [[ -n "${ATF_TOOLCHAIN_DIR}" ]]; then
		export PATH="${ATF_TOOLCHAIN_DIR}/bin:${PATH}"
	fi
	if ! command -v "${CROSS_COMPILE}gcc" >/dev/null 2>&1 \
		&& [[ -z "${ATF_TOOLCHAIN_DIR}" && "${CROSS_COMPILE}" == "aarch64-none-linux-gnu-" ]]; then
		local tc="${TOOLCHAIN_CACHE}/${ATF_TC_NAME}"
		if [[ ! -x "${tc}/bin/${CROSS_COMPILE}gcc" ]]; then
			need_linux_x86_64
			echo "${CROSS_COMPILE}gcc not found; installing ${ATF_TC_NAME} in ${TOOLCHAIN_CACHE}"
			mkdir -p "${TOOLCHAIN_CACHE}"
			fetch_download "${ATF_TC_URL}" "${tc}.tar.xz"
			tar -xJf "${tc}.tar.xz" -C "${TOOLCHAIN_CACHE}"
			rm -f "${tc}.tar.xz"
		fi
		if [[ ! -x "${tc}/bin/${CROSS_COMPILE}gcc" ]]; then
			echo "ERROR: ATF toolchain missing after install: ${tc}/bin/${CROSS_COMPILE}gcc" >&2
			exit 1
		fi
		ATF_TOOLCHAIN_DIR="${tc}"
		export ATF_TOOLCHAIN_DIR
		export PATH="${ATF_TOOLCHAIN_DIR}/bin:${PATH}"
	fi
	if ! command -v "${CROSS_COMPILE}gcc" >/dev/null 2>&1; then
		echo "ERROR: ${CROSS_COMPILE}gcc not found." >&2
		echo "       Set ATF_TOOLCHAIN_DIR to the toolchain root (bin/ is prepended to PATH)," >&2
		echo "       or set CROSS_COMPILE to the compiler prefix." >&2
		exit 1
	fi
	export CROSS_COMPILE
	echo "ATF compiler: $(command -v "${CROSS_COMPILE}gcc")"
	if [[ -n "${ATF_TOOLCHAIN_DIR}" ]]; then
		echo "ATF_TOOLCHAIN_DIR: ${ATF_TOOLCHAIN_DIR}"
	fi
}

# Print an installed SDK that has aarch64-zephyr-elf and is at least <version>.
find_zephyr_sdk() {
	local want="$1" dir have reg
	local -a dirs=("${TOOLCHAIN_CACHE}/zephyr-sdk-${want}")
	for reg in "${HOME}"/.cmake/packages/Zephyr-sdk/*; do
		[[ -f "${reg}" ]] && dirs+=("$(dirname "$(head -n1 "${reg}")")")
	done
	dirs+=("${HOME}"/zephyr-sdk-* /opt/zephyr-sdk-* /usr/local/zephyr-sdk-*)
	for dir in "${dirs[@]}"; do
		[[ -f "${dir}/sdk_version" ]] || continue
		[[ -x "${dir}/aarch64-zephyr-elf/bin/aarch64-zephyr-elf-gcc" \
			|| -x "${dir}/gnu/aarch64-zephyr-elf/bin/aarch64-zephyr-elf-gcc" ]] || continue
		have="$(cat "${dir}/sdk_version")"
		if [[ "$(printf '%s\n%s\n' "${want}" "${have}" | sort -V | head -n1)" == "${want}" ]]; then
			echo "${dir}"
			return 0
		fi
	done
	return 1
}

ensure_zephyr_sdk() {
	# Prefer an explicit path. Otherwise install the SDK version required by
	# this Zephyr tree (${ZEPHYR_SRC}/SDK_VERSION) via west.
	if [[ -z "${ZEPHYR_SDK_INSTALL_DIR}" ]]; then
		local want sdk
		if [[ ! -f "${ZEPHYR_SRC}/SDK_VERSION" ]]; then
			echo "ERROR: ${ZEPHYR_SRC}/SDK_VERSION missing; run make init first." >&2
			exit 1
		fi
		want="$(tr -d '[:space:]' < "${ZEPHYR_SRC}/SDK_VERSION")"
		if ! sdk="$(find_zephyr_sdk "${want}")"; then
			echo "No Zephyr SDK ${want} found; installing via west sdk install"
			mkdir -p "${TOOLCHAIN_CACHE}"
			(
				cd "${WORKSPACE_DIR}"
				ZEPHYR_BASE="${ZEPHYR_SRC}" west sdk install \
					--install-base "${TOOLCHAIN_CACHE}" \
					--toolchains aarch64-zephyr-elf
			) || {
				echo "ERROR: west sdk install failed for SDK ${want}." >&2
				echo "       Set ZEPHYR_SDK_INSTALL_DIR to an existing install, or retry." >&2
				exit 1
			}
			if ! sdk="$(find_zephyr_sdk "${want}")"; then
				sdk="${TOOLCHAIN_CACHE}/zephyr-sdk-${want}"
			fi
		fi
		ZEPHYR_SDK_INSTALL_DIR="${sdk}"
	fi
	local gcc="${ZEPHYR_SDK_INSTALL_DIR}/aarch64-zephyr-elf/bin/aarch64-zephyr-elf-gcc"
	[[ -x "${gcc}" ]] || gcc="${ZEPHYR_SDK_INSTALL_DIR}/gnu/aarch64-zephyr-elf/bin/aarch64-zephyr-elf-gcc"
	if [[ ! -x "${gcc}" ]]; then
		echo "ERROR: Zephyr SDK compiler not found: ${gcc}" >&2
		echo "       Set ZEPHYR_SDK_INSTALL_DIR to a Zephyr SDK install, or leave it empty." >&2
		exit 1
	fi
	export ZEPHYR_SDK_INSTALL_DIR
	echo "Zephyr SDK: ${ZEPHYR_SDK_INSTALL_DIR}"
}

init_workspace() {
	export PIP_CACHE_DIR="${SCRIPT_DIR}/.pip-cache"
	export TMPDIR="${SCRIPT_DIR}/.tmp"
	mkdir -p "${PIP_CACHE_DIR}" "${TMPDIR}"
	if ! command -v git >/dev/null 2>&1; then
		echo "ERROR: git not found. It is required to fetch Zephyr and ATF." >&2
		exit 1
	fi

	if [[ ! -x "${VENV}/bin/west" ]]; then
		if ! "${PYTHON}" -m venv "${VENV}"; then
			echo "ERROR: could not create a virtualenv with ${PYTHON}." >&2
			echo "       Install that interpreter's venv module and try again." >&2
			exit 1
		fi
		use_west
		"${VENV}/bin/python" -m pip install -U pip west
	else
		use_west
	fi
	if ! command -v west >/dev/null 2>&1; then
		echo "ERROR: west not found after creating ${VENV}." >&2
		echo "       Set PYTHON to an interpreter that can create that virtualenv." >&2
		exit 1
	fi

	# software/ is the west workspace root; this folder is the manifest repo.
	if [[ "$(basename "${SCRIPT_DIR}")" != "zephyr" ]]; then
		echo "ERROR: design folder must be named 'zephyr' (west.yml self: path: zephyr)." >&2
		echo "       Got: ${SCRIPT_DIR}" >&2
		exit 1
	fi
	if [[ ! -d "${WORKSPACE_DIR}/.west" ]]; then
		echo "[STEP] west init -l at ${WORKSPACE_DIR} (manifest: zephyr/)"
		(
			cd "${WORKSPACE_DIR}"
			west init -l --mf west.yml zephyr
		)
	else
		echo "[STEP] west workspace already present at ${WORKSPACE_DIR}"
	fi

	(
		cd "${WORKSPACE_DIR}"
		west config manifest.file west.yml
	)

	echo "[STEP] west update"
	# Optional clone cache. RYO_DIR is empty unless make/env sets it.
	# The cache must use the same project paths as west.yml (zephyrproject/zephyr, ...).
	local path_cache_args=()
	if [[ -n "${RYO_DIR}" ]]; then
		local ryo_ws="${RYO_DIR}/build_output/zephyr-socfpga/zephyr"
		if [[ -d "${ryo_ws}/zephyrproject/zephyr/.git" || -d "${ryo_ws}/src/zephyr/.git" ]]; then
			path_cache_args+=(--path-cache "${ryo_ws}")
			echo "Using local path-cache: ${ryo_ws}"
		else
			echo "WARNING: RYO_DIR=${RYO_DIR} has no zephyrproject/zephyr/.git; west update will fetch remotes." >&2
		fi
	fi

	cd "${WORKSPACE_DIR}"
	if ! west update "${path_cache_args[@]}"; then
		if [[ -d "${ZEPHYR_SRC}" && -f "${ATF_SRC}/Makefile" ]]; then
			echo "WARNING: west update could not fetch from GitHub (auth/network)."
			echo "         Continuing with existing local Zephyr/ATF trees."
		else
			echo "ERROR: west update failed and required repos are missing." >&2
			echo "       Zephyr: ${ZEPHYR_SRC}" >&2
			echo "       ATF:    ${ATF_SRC}" >&2
			echo "       Set RYO_DIR to a local west workspace to use as --path-cache, or fix GitHub access." >&2
			exit 1
		fi
	fi
	# requirements-base.txt is what a build needs. The full requirements.txt
	# also installs compliance tools, which need extra host libraries.
	if [[ ! -f "${ZEPHYR_SRC}/scripts/requirements-base.txt" ]]; then
		echo "ERROR: Zephyr tree incomplete: ${ZEPHYR_SRC}/scripts/requirements-base.txt missing." >&2
		echo "       Run west update from ${WORKSPACE_DIR} (check network / RYO_DIR)." >&2
		exit 1
	fi
	"${VENV}/bin/python" -m pip install -r "${ZEPHYR_SRC}/scripts/requirements-base.txt"
	west zephyr-export

	echo "Workspace ready: ${WORKSPACE_DIR}"
	echo "  manifest: ${SCRIPT_DIR}"
	echo "  Zephyr: ${ZEPHYR_SRC}"
	echo "  fatfs:  ${FATFS_SRC}$([[ -d "${FATFS_SRC}" ]] || echo ' (not present)')"
	echo "  ATF:    ${ATF_SRC}"
	write_init_stamp
}

discover_drivers() {
	shopt -s nullglob
	local drv=("${SCRIPT_DIR}"/drivers/*/*.c)
	shopt -u nullglob
	if [[ ${#drv[@]} -gt 0 ]]; then
		echo "Out-of-tree drivers:"
		printf '  %s\n' "${drv[@]}"
	else
		echo "No drivers/*/*.c files found"
	fi
}

resolve_app_dir() {
	APP="custom"
	APP_DIR="${SCRIPT_DIR}/app"
	if [[ ! -d "${APP_DIR}" || ! -f "${APP_DIR}/CMakeLists.txt" ]]; then
		echo "ERROR: application not found: ${APP_DIR}" >&2
		exit 1
	fi
	echo "Application: ${APP_DIR}"
}

# Stamp inputs that require a pristine west build when they change.
# Overlay file contents are tracked by Zephyr; snippet path stamped here.
build_gsrd_inputs_stamp() {
	cat <<EOF
BOARD=${BOARD}
BOOT_SOURCE=${BOOT_MODE}
SNIPPET=${SNIPPET}
DESIGN_OVERLAY=${DESIGN_OVERLAY}
EOF
}

# Decide west -p mode. On auto, force always when the input stamp changed.
resolve_pristine_mode() {
	local requested="${PRISTINE}" stamp_file="${BUILD_DIR}/.gsrd_inputs" new_stamp
	WEST_PRISTINE="${requested}"
	case "${requested}" in
		always|never|auto) ;;
		*)
			echo "ERROR: PRISTINE must be auto|always|never (got '${requested}')" >&2
			exit 1
			;;
	esac
	new_stamp="$(build_gsrd_inputs_stamp)"
	if [[ "${requested}" == "auto" ]]; then
		if [[ ! -f "${stamp_file}" ]]; then
			WEST_PRISTINE="always"
			echo "PRISTINE=auto: no previous input stamp -> west -p always"
		elif ! printf '%s\n' "${new_stamp}" | cmp -s "${stamp_file}" -; then
			WEST_PRISTINE="always"
			echo "PRISTINE=auto: build inputs changed -> west -p always"
			echo "  (BOARD / BOOT_SOURCE / SNIPPET)"
		else
			WEST_PRISTINE="auto"
			echo "PRISTINE=auto: build inputs unchanged -> west -p auto"
		fi
	else
		echo "PRISTINE=${requested} -> west -p ${requested}"
	fi
	# Persist the stamp for the next run (written after a successful west build).
	GSRD_INPUTS_STAMP_CONTENT="${new_stamp}"
}

# ATF boot-source make flags for the current BOOT_MODE (byte-stable for stamps).
resolve_atf_boot_flags() {
	ATF_BOOT_FLAGS=()
	case "${BOOT_MODE}" in
		sd) ATF_BOOT_FLAGS+=(SOCFPGA_BOOT_SOURCE_SDMMC=1) ;;
		qspi) ATF_BOOT_FLAGS+=(SOCFPGA_BOOT_SOURCE_QSPI=1) ;;
		*)
			echo "ERROR: unsupported boot mode '${BOOT_MODE}' (use sd or qspi)" >&2
			exit 1
			;;
	esac
}

# Stamp identity: boot source + ATF git sha + exact ATF make variable flags.
atf_stamp_content() {
	local sha
	sha="$(git -C "${ATF_SRC}" rev-parse HEAD 2>/dev/null || echo unknown)"
	cat <<EOF
BOOT_SOURCE=${BOOT_MODE}
ATF_GIT_SHA=${sha}
PLAT=agilex5
PRELOADED_BL33_BASE=${PRELOADED_BL33_BASE}
BUILD_BASE=${BUILD_DIR}/atf
SOCFPGA_SIP_SVC_V3=0
${ATF_BOOT_FLAGS[*]}
EOF
}

write_atf_stamp() {
	atf_stamp_content > "${BUILD_DIR}/.atf_stamp"
}

# Run the ATF make line (must stay byte-for-byte the same as a full build).
# Pass CROSS_COMPILE on the command line so ATF does not rely only on ambient PATH.
# Clear MAKELEVEL/MAKEFLAGS so this is a top-level Make (not nested under `make sd`),
# and put ATF_TOOLCHAIN_DIR/bin on PATH (TF-A prints "could not be identified" and
# then fails with a misleading "invalid syntax in conditional" if gcc is missing).
run_atf_make() {
	local make_bin="${GSRD_MAKE:-$(command -v make)}"
	local atf_path="${PATH}"
	if [[ -n "${ATF_TOOLCHAIN_DIR:-}" && -d "${ATF_TOOLCHAIN_DIR}/bin" ]]; then
		atf_path="${ATF_TOOLCHAIN_DIR}/bin:${atf_path}"
	fi
	if ! PATH="${atf_path}" command -v "${CROSS_COMPILE}gcc" >/dev/null 2>&1; then
		echo "ERROR: ${CROSS_COMPILE}gcc not on PATH for ATF make." >&2
		echo "       ATF_TOOLCHAIN_DIR=${ATF_TOOLCHAIN_DIR:-<empty>}" >&2
		exit 1
	fi
	echo "ATF make (${make_bin}): PLAT=agilex5 PRELOADED_BL33_BASE=${PRELOADED_BL33_BASE} BUILD_BASE=${BUILD_DIR}/atf CROSS_COMPILE=${CROSS_COMPILE} ${ATF_BOOT_FLAGS[*]} SOCFPGA_SIP_SVC_V3=0 bl2 bl31 fiptool"
	echo "ATF PATH gcc: $(PATH="${atf_path}" command -v "${CROSS_COMPILE}gcc")"
	env -u MAKELEVEL -u MAKEFLAGS -u MFLAGS \
		MAKE="${make_bin}" \
		PATH="${atf_path}" \
		"${make_bin}" -C "${ATF_SRC}" -j "${JOBS}" \
		PLAT=agilex5 \
		PRELOADED_BL33_BASE="${PRELOADED_BL33_BASE}" \
		BUILD_BASE="${BUILD_DIR}/atf" \
		CROSS_COMPILE="${CROSS_COMPILE}" \
		"${ATF_BOOT_FLAGS[@]}" \
		SOCFPGA_SIP_SVC_V3=0 \
		bl2 bl31 fiptool
}

# Stage BL2 hex/bin and boot-source stamps consumed by simics/zephyr/runsimics.sh.
stage_bl2_outputs() {
	local bl2 objcopy
	bl2="${BUILD_DIR}/atf/agilex5/release/bl2.bin"
	if [[ ! -f "${bl2}" ]]; then
		echo "ERROR: ATF BL2 missing: ${bl2}" >&2
		exit 1
	fi
	objcopy="$(command -v "${CROSS_COMPILE}objcopy" || command -v objcopy)"
	"${objcopy}" -I binary -O ihex --change-addresses 0x00000000 \
		"${bl2}" "${OUTPUT_DIR}/bl2.hex"
	record_output "${OUTPUT_DIR}/bl2.hex"
	cp -f "${bl2}" "${OUTPUT_DIR}/bl2.bin"
	record_output "${OUTPUT_DIR}/bl2.bin"
	# Record BL2 boot source for runsimics.sh (.gsrd_bl2_boot preferred).
	echo "${BOOT_MODE}" > "${OUTPUT_DIR}/.gsrd_bl2_boot"
	echo "${BOOT_MODE}" > "${OUTPUT_DIR}/.bl2_boot_source"
}

# Full build: always invoke ATF make.
ensure_atf() {
	resolve_atf_boot_flags
	run_atf_make
	stage_bl2_outputs
	write_atf_stamp
}

build_fip() {
	local bl31 fiptool zephyr_bin fip
	bl31="${BUILD_DIR}/atf/agilex5/release/bl31.bin"
	fiptool="${ATF_SRC}/tools/fiptool/fiptool"
	zephyr_bin="${BUILD_DIR}/zephyr/zephyr/zephyr.bin"
	if [[ ! -f "${bl31}" ]]; then
		echo "ERROR: ATF BL31 missing: ${bl31}" >&2
		exit 1
	fi
	if [[ ! -f "${zephyr_bin}" ]]; then
		echo "ERROR: zephyr.bin missing: ${zephyr_bin}" >&2
		echo "       run make build BOOT=${BOOT_MODE} first" >&2
		exit 3
	fi
	if [[ ! -x "${fiptool}" ]]; then
		echo "ERROR: fiptool missing: ${fiptool}" >&2
		exit 1
	fi
	echo "--> fip.bin (BL31 + zephyr.bin)"
	fip="${OUTPUT_DIR}/fip.bin"
	"${fiptool}" create --soc-fw "${bl31}" --nt-fw "${zephyr_bin}" "${fip}"
	record_output "${fip}"
	cp -f "${bl31}" "${OUTPUT_DIR}/bl31.bin"
	record_output "${OUTPUT_DIR}/bl31.bin"
	cp -f "${zephyr_bin}" "${OUTPUT_DIR}/zephyr.bin"
	record_output "${OUTPUT_DIR}/zephyr.bin"
}

# SD / QSPI packaging.
package_boot_image() {
	local fip
	fip="${OUTPUT_DIR}/fip.bin"
	echo "--> package ${BOOT_MODE}"
	case "${BOOT_MODE}" in
		sd)
			if ! [[ "${SD_CARD_SIZE_GB}" =~ ^[0-9]+$ ]] || \
				[[ "${SD_CARD_SIZE_GB}" -lt 1 || "${SD_CARD_SIZE_GB}" -gt 256 ]]; then
				echo "ERROR: SD_CARD_SIZE_GB must be an integer 1..256 (got '${SD_CARD_SIZE_GB}')" >&2
				exit 1
			fi
			# Script sizes the image in MB (1024 MB per GB).
			"${SCRIPT_DIR}/scripts/make_sd_image.sh" \
				--fip="${fip}" \
				--out="${OUTPUT_DIR}/sdcard.img" \
				--card-size-mb="$((SD_CARD_SIZE_GB * 1024))"
			record_output "${OUTPUT_DIR}/sdcard.img"
			echo "SUCCESS: ${OUTPUT_DIR}/sdcard.img"
			echo "BL2 hex: ${OUTPUT_DIR}/bl2.hex"
			# Sparse sdcard.img keeps the archive small on local disks.
			tar --sparse -C "${OUTPUT_DIR}" -czf "${OUTPUT_DIR}/sdimage.tar.gz" sdcard.img
			record_output "${OUTPUT_DIR}/sdimage.tar.gz"
			if command -v md5sum >/dev/null 2>&1; then
				(cd "${OUTPUT_DIR}" && md5sum sdimage.tar.gz > sdimage.tar.gz.md5sum)
			else
				"${PYTHON}" - "${OUTPUT_DIR}/sdimage.tar.gz" "${OUTPUT_DIR}/sdimage.tar.gz.md5sum" <<'PY'
import hashlib, sys
src, dst = sys.argv[1], sys.argv[2]
h = hashlib.md5()
with open(src, "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        h.update(chunk)
with open(dst, "w", encoding="utf-8") as out:
    out.write(f"{h.hexdigest()}  sdimage.tar.gz\n")
PY
			fi
			record_output "${OUTPUT_DIR}/sdimage.tar.gz.md5sum"
			echo "SUCCESS: ${OUTPUT_DIR}/sdimage.tar.gz"
			echo "SUCCESS: ${OUTPUT_DIR}/sdimage.tar.gz.md5sum"
			;;
		qspi)
			echo "SUCCESS: QSPI software artifacts in ${OUTPUT_DIR}"
			echo "         (bl2.hex, bl31.bin, fip.bin, zephyr.bin, zephyr.elf)"
			;;
		*)
			echo "ERROR: unsupported boot mode '${BOOT_MODE}' (use sd or qspi)" >&2
			exit 1
			;;
	esac
}

build_firmware() {
	local zephyr_src="${ZEPHYR_SRC}"
	local zephyr_bin zephyr_elf

	# Auto-init when anything is missing or the init stamp is stale.
	ensure_init
	if [[ ! -x "${VENV}/bin/west" ]]; then
		echo "ERROR: west not found at ${VENV}/bin/west." >&2
		echo "       Set PYTHON to an interpreter that can create that virtualenv." >&2
		exit 1
	fi

	GSRD_MAKE="$(command -v make)"
	export GSRD_MAKE
	ensure_atf_toolchain
	use_west
	ensure_ninja
	ensure_zephyr_sdk

	apply_patches "${ATF_SRC}" "${SCRIPT_DIR}/patches/atf"
	apply_patches "${zephyr_src}" "${SCRIPT_DIR}/patches/zephyr"

	mkdir -p "${BUILD_DIR}" "${OUTPUT_DIR}"

	echo "=========================================================="
	echo " Agilex 5 Zephyr  |  boot=${BOOT_MODE}  board=${BOARD}  app=${APP}"
	echo "=========================================================="
	resolve_app_dir
	check_design_snippet
	discover_drivers

	echo "--> [1/4] ATF BL2 + BL31 + fiptool"
	ensure_atf

	echo "--> [2/4] Zephyr application (${APP_DIR})"

	resolve_pristine_mode
	cd "${WORKSPACE_DIR}"
	west build -p "${WEST_PRISTINE}" -b "${BOARD}" \
		-S "${SNIPPET}" \
		-d "${BUILD_DIR}/zephyr" "${APP_DIR}"
	printf '%s\n' "${GSRD_INPUTS_STAMP_CONTENT}" > "${BUILD_DIR}/.gsrd_inputs"
	zephyr_bin="${BUILD_DIR}/zephyr/zephyr/zephyr.bin"
	zephyr_elf="${BUILD_DIR}/zephyr/zephyr/zephyr.elf"
	cp -f "${zephyr_elf}" "${OUTPUT_DIR}/zephyr.elf"
	record_output "${OUTPUT_DIR}/zephyr.elf"

	echo "--> [3/4] fip.bin (BL31 + zephyr.bin)"
	build_fip

	echo "--> [4/4] package ${BOOT_MODE}"
	package_boot_image
	write_scm_txt

	echo "=========================================================="
	echo " BUILD COMPLETE"
	echo "=========================================================="
	echo "  bl31.bin / zephyr.elf / scm.txt staged in ${OUTPUT_DIR}"
}

# Record frozen west revisions via the west CLI.
write_scm_txt() {
	local scm="${OUTPUT_DIR}/scm.txt"
	{
		echo "# Agilex 5 Zephyr SCM snapshot"
		echo "# generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
		echo "boot_source=${BOOT_MODE}"
		echo "board=${BOARD}"
		echo "app_dir=${APP_DIR}"
		echo "design_repo_HEAD=$(git -C "${SCRIPT_DIR}" rev-parse HEAD 2>/dev/null || echo unknown)"
		echo
		echo "===== west manifest --freeze ====="
	} > "${scm}"
	if command -v west >/dev/null 2>&1; then
		if ! (cd "${WORKSPACE_DIR}" && west manifest --freeze >> "${scm}"); then
			echo "# WARNING: west manifest --freeze failed" >> "${scm}"
			echo "WARNING: west manifest --freeze failed" >&2
		fi
	else
		echo "# WARNING: west not on PATH" >> "${scm}"
		echo "WARNING: west not on PATH" >&2
	fi
	record_output "${scm}"
	echo "SUCCESS: ${scm}"
}

# -----------------------------------------------------------------------------
# CLI (flags / make GSRD_* / env). Defaults: BOOT=sd, SD_CARD_SIZE_GB=1.
# -----------------------------------------------------------------------------
while [[ "$#" -gt 0 ]]; do
	case "$1" in
		--init) ACTION="init" ;;
		--info) ACTION="info" ;;
		--boot=*) BOOT_MODE="${1#*=}" ;;
		--boot)
			shift
			[[ "$#" -gt 0 ]] || { echo "ERROR: --boot requires sd|qspi" >&2; exit 1; }
			BOOT_MODE="$1"
			;;
		--sd-card-size=*) SD_CARD_SIZE_GB="${1#*=}" ;;
		--sd-card-size)
			shift
			[[ "$#" -gt 0 ]] || { echo "ERROR: --sd-card-size requires an integer GB" >&2; exit 1; }
			SD_CARD_SIZE_GB="$1"
			;;
		-h|--help)
			echo "Usage: ./build.sh --init | [--boot=sd|qspi] [--sd-card-size=N]"
			echo "       ./build.sh --info"
			echo "       Defaults: BOOT=sd, SD_CARD_SIZE_GB=1."
			exit 0
			;;
		*)
			echo "Unknown option: $1" >&2
			exit 1
			;;
	esac
	shift
done

# make command-line overrides (exported as GSRD_*) win over env defaults.
[[ -n "${GSRD_PRISTINE:-}" ]] && PRISTINE="${GSRD_PRISTINE}"
[[ -n "${GSRD_PRELOADED_BL33_BASE:-}" ]] && PRELOADED_BL33_BASE="${GSRD_PRELOADED_BL33_BASE}"
[[ -n "${GSRD_SD_CARD_SIZE_GB:-}" ]] && SD_CARD_SIZE_GB="${GSRD_SD_CARD_SIZE_GB}"
[[ -n "${GSRD_ZEPHYR_SDK_INSTALL_DIR:-}" ]] && ZEPHYR_SDK_INSTALL_DIR="${GSRD_ZEPHYR_SDK_INSTALL_DIR}"
[[ -n "${GSRD_ATF_TOOLCHAIN_DIR:-}" ]] && ATF_TOOLCHAIN_DIR="${GSRD_ATF_TOOLCHAIN_DIR}"
[[ -n "${GSRD_TOOLCHAIN_CACHE:-}" ]] && TOOLCHAIN_CACHE="${GSRD_TOOLCHAIN_CACHE}"
[[ -n "${GSRD_RYO_DIR:-}" ]] && RYO_DIR="${GSRD_RYO_DIR}"
[[ -n "${GSRD_PYTHON:-}" ]] && PYTHON="${GSRD_PYTHON}"
[[ -n "${GSRD_CROSS_COMPILE:-}" ]] && CROSS_COMPILE="${GSRD_CROSS_COMPILE}"

# Final tool-path resolution (cmdline GSRD_* already exported above).
resolve_tool_paths

case "${BOOT_MODE}" in
	sd|qspi) ;;
	*)
		echo "ERROR: BOOT must be sd or qspi (got '${BOOT_MODE}')" >&2
		exit 1
		;;
esac

BUILD_DIR="${SCRIPT_DIR}/build_${BOOT_MODE}"

# -----------------------------------------------------------------------------
# Main
# -----------------------------------------------------------------------------
case "${ACTION}" in
	info)
		resolve_app_dir
		print_resolved
		;;
	init)
		init_workspace
		;;
	build)
		build_firmware
		;;
	*)
		echo "ERROR: unknown action '${ACTION}'" >&2
		exit 1
		;;
esac
