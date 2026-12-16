# Steps to Generate QSPI / Helper JIC Images

This README explains how to generate Quartus programming files from Zephyr build
outputs using `quartus_pfg` and the PFG files in this folder.

## Prerequisites

- Quartus Prime Pro tools must be installed and on `PATH`
- Design SOF available (for example `../../output_files/<revision>.sof`)
- Zephyr binaries in `../output_files/`:
  - `qspi_boot.pfg` (complete QSPI): `bl2.hex` and `fip.bin` (`make qspi`)
  - `qspi_helper.pfg` (FSBL-only / SD): `bl2.hex` (`make sd`)

## Setup

1. Change to the Zephyr output directory:

```bash
cd ../output_files
```

2. Stage the design SOF as `ghrd.sof` (PFG files expect that name):

```bash
# Replace <revision> with your design SOF name (e.g. baseline_a55)
cp ../../output_files/<revision>.sof ghrd.sof
```

3. Copy the PFG into the output directory:

```bash
cp ../scripts/qspi_boot.pfg .          # complete QSPI image
# or
cp ../scripts/qspi_helper.pfg .        # FSBL-only JIC for SD boot
```

## Generate JIC / RPD

```bash
quartus_pfg -c qspi_boot.pfg           # or: quartus_pfg -c qspi_helper.pfg
```

**Outputs**

| PFG | Files | Contents |
|---|---|---|
| `qspi_boot.pfg` | `zephyr_boot.jic`, `.map`, `.rpd` | SOF + BL2 + FIP |
| `qspi_helper.pfg` | `zephyr_boot_sd.jic`, `.map`, `.rpd` | SOF + BL2 (FIP on SD media) |

## Generate HPS SOF (SD)

Embed `bl2.hex` as the HPS FSBL in the design SOF (run from the design
directory, with `bl2.hex` already built):

```bash
# From the design directory (e.g. baseline-a55/)
quartus_pfg -c -o hps_path=software/zephyr/output_files/bl2.hex \
  output_files/<revision>.sof output_files/<revision>_zephyr_sd.sof
```

**Output:** `output_files/<revision>_zephyr_sd.sof`
