#!/usr/bin/env bash
# Copyright (c) 2026 Altera Corporation
# SPDX-License-Identifier: Apache-2.0
#
# Builds sdcard.img from card size in MB (--card-size-mb=).
# build.sh passes SD_CARD_SIZE_GB * 1024.
# Layout:
#   1 MB    — MBR + alignment (partition 1 starts at sector 2048)
#   16 MB   — partition 1, type 0xA2 (raw fip.bin; error if FIP is larger)
#   rest    — partition 2, FAT16 (<=2 GB) or FAT32 (>2 GB)
# BL2 is not on the card; it is programmed with the SOF.
# Large images are sparse so a large GB image does not allocate that much on disk.
set -euo pipefail

PYTHON="${PYTHON:-python3}"

FIP_BIN=""
OUTPUT_IMG=""
BL2_BIN="" # accepted for compatibility; unused (BL2 goes in the JIC)
CARD_SIZE_MB=1024

for arg in "$@"; do
	case "${arg}" in
		--fip=*) FIP_BIN="${arg#*=}" ;;
		--out=*) OUTPUT_IMG="${arg#*=}" ;;
		--bl2=*) BL2_BIN="${arg#*=}" ;;
		--card-size-mb=*|--card-size-mib=*|--size-mib=*) CARD_SIZE_MB="${arg#*=}" ;;
		-h|--help)
			echo "Usage: $0 --fip=fip.bin --out=sdcard.img [--card-size-mb=1024]"
			echo "  Size in MB (1024 MB = 1 GB). Typical: 1024..262144 (1..256 GB)."
			exit 0
			;;
	esac
done

if [[ -z "${FIP_BIN}" || -z "${OUTPUT_IMG}" ]]; then
	echo "Usage: $0 --fip=fip.bin --out=sdcard.img [--card-size-mb=1024]" >&2
	exit 1
fi
if [[ ! -f "${FIP_BIN}" ]]; then
	echo "ERROR: fip not found: ${FIP_BIN}" >&2
	exit 1
fi

if ! [[ "${CARD_SIZE_MB}" =~ ^[0-9]+$ ]]; then
	echo "ERROR: --card-size-mb must be an integer (got '${CARD_SIZE_MB}')" >&2
	exit 1
fi
if [[ "${CARD_SIZE_MB}" -lt 32 || "${CARD_SIZE_MB}" -gt 262144 ]]; then
	echo "ERROR: --card-size-mb must be 32..262144 (1..256 GB) (got ${CARD_SIZE_MB})" >&2
	exit 1
fi

CARD_SIZE_BYTES=$((CARD_SIZE_MB * 1024 * 1024))
A2_SIZE=$((16 * 1024 * 1024))
A2_START=2048
A2_SECTORS=$((A2_SIZE / 512))
A2_END=$((A2_START + A2_SECTORS - 1))
FAT_START=$((A2_END + 1))
FAT_END=$((CARD_SIZE_BYTES / 512 - 1))
FAT_SECTORS=$((FAT_END - FAT_START + 1))
FAT_BYTES=$((FAT_SECTORS * 512))
FAT_KIB=$((FAT_SECTORS / 2))

# FAT16 practical max ~2 GB; larger cards use FAT32.
if [[ "${CARD_SIZE_MB}" -gt 2048 ]]; then
	FAT_KIND=fat32
	FAT_PTYPE=0x0c
else
	FAT_KIND=fat16
	FAT_PTYPE=0x0b
fi

if [[ ${FAT_SECTORS} -lt 64 ]]; then
	echo "ERROR: FAT partition too small (${FAT_SECTORS} sectors); increase --card-size-mb" >&2
	exit 1
fi

if [[ $(stat -c %s "${FIP_BIN}") -gt ${A2_SIZE} ]]; then
	echo "ERROR: fip.bin larger than A2 partition (${A2_SIZE} bytes)" >&2
	exit 1
fi

echo "--> Generating ${CARD_SIZE_MB} MB SD card image: ${OUTPUT_IMG}"
echo "    p1 type 0xA2 sectors ${A2_START}-${A2_END} (16 MB FIP)"
echo "    p2 type ${FAT_PTYPE} sectors ${FAT_START}-${FAT_END} (remainder ${FAT_KIND})"
[[ -n "${BL2_BIN}" ]] && echo "    (note: --bl2 ignored; BL2 belongs in the JIC)"

rm -f "${OUTPUT_IMG}"
# Sparse file: logical size = card size; only written regions use disk.
truncate -s "${CARD_SIZE_BYTES}" "${OUTPUT_IMG}"

write_mbr_python() {
	# Pure-Python DOS MBR — no sfdisk/parted/guestfish required.
	"${PYTHON}" - "${OUTPUT_IMG}" "${A2_START}" "${A2_SECTORS}" "${FAT_START}" "${FAT_SECTORS}" "${FAT_PTYPE}" <<'PY'
import struct, sys

path, a2_start, a2_sectors, fat_start, fat_sectors, fat_ptype = sys.argv[1:7]
a2_start, a2_sectors = int(a2_start), int(a2_sectors)
fat_start, fat_sectors = int(fat_start), int(fat_sectors)
fat_ptype = int(fat_ptype, 0)

def chs_dummy():
    # LBA-only volumes; CHS fields are unused by modern firmware.
    return (0x00, 0x01, 0x01), (0x00, 0x01, 0x01)

def part_entry(boot, ptype, lba_start, lba_count):
    sh, ss, sc = chs_dummy()[0]
    eh, es, ec = chs_dummy()[1]
    return struct.pack("<BBBBBBBBII",
                       boot, sh, ss, sc, ptype, eh, es, ec,
                       lba_start, lba_count)

with open(path, "r+b") as f:
    f.seek(446)
    f.write(part_entry(0x00, 0xA2, a2_start, a2_sectors))
    f.write(part_entry(0x00, fat_ptype, fat_start, fat_sectors))
    f.write(b"\x00" * 32)  # unused entries 3 and 4
    f.seek(510)
    f.write(b"\x55\xAA")
PY
}

if command -v sfdisk >/dev/null 2>&1; then
	sfdisk --force "${OUTPUT_IMG}" >/dev/null <<EOF
label: dos
${A2_START},${A2_SECTORS},0xa2
${FAT_START},,${FAT_PTYPE}
EOF
elif command -v parted >/dev/null 2>&1; then
	parted -s "${OUTPUT_IMG}" mklabel msdos
	parted -s "${OUTPUT_IMG}" unit s mkpart primary ${A2_START} ${A2_END}
	parted -s "${OUTPUT_IMG}" unit s mkpart primary ${FAT_START} ${FAT_END}
	"${PYTHON}" - "${OUTPUT_IMG}" "${FAT_PTYPE}" <<'PY'
import sys
path, fat_ptype = sys.argv[1], int(sys.argv[2], 0)
with open(path, "r+b") as f:
    f.seek(446)
    p1 = bytearray(f.read(16)); p2 = bytearray(f.read(16))
    p1[4] = 0xA2; p2[4] = fat_ptype
    f.seek(446); f.write(p1); f.write(p2)
PY
elif command -v "${PYTHON}" >/dev/null 2>&1; then
	write_mbr_python
else
	echo "ERROR: need sfdisk, parted, or python3 to partition the image" >&2
	exit 1
fi

# Raw FIP into partition 1
dd if="${FIP_BIN}" of="${OUTPUT_IMG}" bs=512 seek=${A2_START} conv=notrunc status=none

# Empty FAT filesystem into partition 2 (boot only needs the A2/FIP partition).
format_fat_mkfs() {
	local temp_fat mkfs_args
	temp_fat="$(mktemp)"
	# Sparse backing file; mkfs writes metadata only.
	truncate -s "${FAT_BYTES}" "${temp_fat}"
	if [[ "${FAT_KIND}" == fat32 ]]; then
		mkfs_args=(-F 32)
	else
		mkfs_args=(-F 16)
	fi
	mkfs.vfat "${mkfs_args[@]}" "${temp_fat}" >/dev/null
	dd if="${temp_fat}" of="${OUTPUT_IMG}" bs=512 seek=${FAT_START} conv=notrunc,sparse status=none
	rm -f "${temp_fat}"
}

format_fat_python16() {
	"${PYTHON}" - "${OUTPUT_IMG}" "${FAT_START}" "${FAT_SECTORS}" <<'PY'
import struct, sys

path = sys.argv[1]
fat_lba = int(sys.argv[2])
total = int(sys.argv[3])
bps, spc, reserved, nfats, roots = 512, 8, 1, 2, 512
root_secs = (roots * 32 + bps - 1) // bps
fat_sz = 32
for _ in range(12):
    data = total - reserved - root_secs - nfats * fat_sz
    if data < spc:
        raise SystemExit("FAT region too small")
    clusters = data // spc
    need = ((clusters + 2) * 2 + bps - 1) // bps
    if need == fat_sz:
        break
    fat_sz = max(1, need)

bs = bytearray(bps)
bs[0:3] = b"\xeb\x3c\x90"
bs[3:11] = b"MSDOS5.0"
# BIOS Parameter Block @ offset 11 (FAT16)
struct.pack_into("<HBHBHHBHHHII", bs, 11,
                 bps, spc, reserved, nfats, roots,
                 0, 0xF8, fat_sz, 63, 255, fat_lba, total)
bs[64] = 0x80
bs[66] = 0x29
bs[67:71] = b"\x12\x34\x56\x78"
bs[71:82] = b"ZEPHYR_SD  "
bs[82:90] = b"FAT16   "
bs[510:512] = b"\x55\xaa"

fat = bytearray(fat_sz * bps)
struct.pack_into("<HH", fat, 0, 0xFFF8, 0xFFFF)
with open(path, "r+b") as f:
    f.seek(fat_lba * bps)
    f.write(bs)
    for _ in range(nfats):
        f.write(fat)
    f.write(b"\x00" * (root_secs * bps))
PY
}

format_fat_python32() {
	# Minimal empty FAT32 (no mkfs.vfat). Writes BPB + FSInfo + FATs + empty root.
	"${PYTHON}" - "${OUTPUT_IMG}" "${FAT_START}" "${FAT_SECTORS}" <<'PY'
import struct, sys

path = sys.argv[1]
fat_lba = int(sys.argv[2])
total = int(sys.argv[3])
bps, spc, reserved, nfats = 512, 8, 32, 2
root_clust = 2
fat_sz = 1
for _ in range(24):
    data = total - reserved - nfats * fat_sz
    if data < spc:
        raise SystemExit("FAT32 region too small")
    clusters = data // spc
    need = ((clusters + 2) * 4 + bps - 1) // bps
    if need == fat_sz:
        break
    fat_sz = max(1, need)
else:
    raise SystemExit("FAT32 size did not converge")

bs = bytearray(bps)
bs[0:3] = b"\xeb\x58\x90"
bs[3:11] = b"MSDOS5.0"
struct.pack_into("<HBHBHHBHHHII", bs, 11,
                 bps, spc, reserved, nfats, 0,
                 0, 0xF8, 0, 63, 255, fat_lba, total)
struct.pack_into("<IHHI", bs, 36, fat_sz, 0, root_clust, 1)
bs[64] = 0x80
bs[66] = 0x29
bs[67:71] = b"\x12\x34\x56\x78"
bs[71:82] = b"ZEPHYR_SD  "
bs[82:90] = b"FAT32   "
bs[510:512] = b"\x55\xaa"

fsinfo = bytearray(bps)
fsinfo[0:4] = b"RRaA"
fsinfo[484:488] = b"rrAa"
struct.pack_into("<II", fsinfo, 488, 0xFFFFFFFF, 0xFFFFFFFF)
fsinfo[510:512] = b"\x55\xaa"

fat = bytearray(fat_sz * bps)
struct.pack_into("<III", fat, 0, 0x0FFFFFF8, 0x0FFFFFFF, 0x0FFFFFFF)

with open(path, "r+b") as f:
    f.seek(fat_lba * bps)
    f.write(bs)
    f.write(fsinfo)
    f.write(b"\x00" * ((reserved - 2) * bps))
    for _ in range(nfats):
        f.write(fat)
    f.write(b"\x00" * (spc * bps))  # empty root cluster
PY
}

if command -v mkfs.vfat >/dev/null 2>&1; then
	format_fat_mkfs
elif command -v "${PYTHON}" >/dev/null 2>&1; then
	if [[ "${FAT_KIND}" == fat32 ]]; then
		format_fat_python32
	else
		format_fat_python16
	fi
else
	echo "WARNING: no mkfs.vfat/python3; FAT partition left unformatted" >&2
fi


echo "--> SD card image ready: ${OUTPUT_IMG}"
