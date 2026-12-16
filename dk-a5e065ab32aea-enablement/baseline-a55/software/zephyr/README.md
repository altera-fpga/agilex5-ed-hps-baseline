# Zephyr — Baseline-A55 (Agilex 5 E-Series DevKit)

Build Zephyr SD or QSPI boot images for the **Baseline-A55** FPGA design on the
Agilex 5 E-Series DevKit (`dk-a5e065ab32aea-enablement`).

**Boot flow:** SDM → ATF BL2 → ATF BL31 → Zephyr. ATF and Zephyr are packed into
`fip.bin`, then into an SD card image (or left as `fip.bin` for QSPI).

Run all commands from this directory. Design-specific (customer) source files
you edit when the FPGA design changes are:

| File | Purpose |
|---|---|
| `boards/custom_baseline_a55.overlay` | Design overlay: declare FPGA soft IP (disabled by default) |
| `snippets/baseline-a55/` | Snippet: apply design overlay (`-S baseline-a55`) |
| `app/boards/intel_socfpga_agilex5_socdk.overlay` | App overlay: app-only HPS enables |
| `app/prj.conf` | Application and peripheral Kconfig |
| `app/` | Custom Zephyr application for this design (`prj.conf` + sources) |

## Prerequisites

| Requirement | Notes |
|---|---|
| Host OS | Ubuntu 22.04 LTS or later recommended |
| GNU Make | **4.3 or newer** (older Make fails building ATF / `libfdt`) |
| CMake | 3.28.0 or newer |
| Python | 3.12+ (set `PYTHON=` on the make command line if the default is older) |

Host packages:

```bash
sudo apt install git curl python3 python3-venv cmake xz-utils make gcc libssl-dev
```

The first `make` creates `.venv/` and fetches Zephyr, modules, and ATF next to
this folder (under `software/`). Set `https_proxy` when a proxy is required.

## Directory layout

Run builds from this directory (`software/zephyr/`). West uses the parent
`software/` directory as its workspace root. After `make init` or the first
build, the layout looks like this:

```text
software/
├── .west/                           # west workspace metadata
├── zephyr/                          # this folder (design sources + west.yml)
│   ├── west.yml
│   ├── app/
│   ├── boards/, drivers/, …
│   └── .venv/
├── zephyrproject/zephyr/            # Zephyr source (from west.yml)
├── modules/                         # imported modules (for example, fatfs)
└── bootloader/tf-a/                 # Arm Trusted Firmware
```

**Downloaded on first build** into `.toolchain/` when not already installed
(Linux x86_64):

- Arm GNU 14.3.rel1 (`aarch64-none-linux-gnu-gcc`), unless `ATF_TOOLCHAIN_DIR`
  or the compiler is already on `PATH`
- Zephyr SDK matching `../zephyrproject/zephyr/SDK_VERSION` via
  `west sdk install` (aarch64 + host tools into `TOOLCHAIN_CACHE`), unless
  `ZEPHYR_SDK_INSTALL_DIR` is set
- `ninja`, into `.venv/` when it is not on `PATH`

**Optional:**

- Simics on `PATH` (`simics` / `simics_intelfpga_cli`) for
  `../../simics/zephyr/runsimics.sh`.
- Quartus Prime Pro on `PATH` — required to create QSPI / helper JIC images
  (see `scripts/README.md`). Needs a design `.sof` under `../../output_files/`.

## Quick start

1. **Prerequisites** — install the host packages and tools above.
2. **Build** from this directory:

```bash
make          # default: SD boot
# or
make sd
make qspi
```

Zephyr application Kconfig lives in `app/prj.conf` (or use
`west build -t menuconfig` from the west workspace).

3. **Outputs** appear in `output_files/` (see [Output files](#output-files)).
4. **QSPI / helper JIC** — follow `scripts/README.md` when you need `.jic` /
   `.rpd` programming files.
5. **Boot** in Simics or on hardware using the manual steps below.

## Command model

| Command | Meaning |
|---|---|
| `make` | Default goal = `make build` (`BOOT=sd`) |
| `make build` | Build images for `BOOT=sd\|qspi` |
| `make sd` / `make qspi` | Build that boot source |
| `make init` | Optional; never required (`build` auto-inits) |
| `make info` | Print build settings |
| `make clean` / `make distclean` | Remove build outputs / also `.venv`, `.toolchain`, and `software/` west artifacts |

## Tool paths

Set machine paths on the make command line (or optionally in `local.env`).
Precedence:

`make … VAR=` > `local.env` (optional) > environment > auto-detect > default

| Variable | Default / auto |
|---|---|
| `ZEPHYR_SDK_INSTALL_DIR` | Installed SDK, or `west sdk install` into `TOOLCHAIN_CACHE` (version from `SDK_VERSION`) |
| `ATF_TOOLCHAIN_DIR` | Compiler on `PATH`, or auto-set to the download under `TOOLCHAIN_CACHE` |
| `TOOLCHAIN_CACHE` | `.toolchain` in this folder |
| `RYO_DIR` / `PYTHON` / `CROSS_COMPILE` | Auto-detect or defaults in `build.sh` |

## Sources

Zephyr, ATF, and imported modules (for example, `fatfs`) come from `west.yml`.
Edit that file to change remotes or revisions. Out-of-tree drivers register
through `zephyr/module.yml`. `output_files/scm.txt` records URL, revision, and
SHA for every project after a build.

## Build options

Make / environment overrides (defaults below). The application lives in `app/`.

| Option | Default | Meaning |
|---|---|---|
| Boot source (`BOOT=sd` or `qspi`) | `sd` | SD or QSPI only (`make sd` / `make qspi`) |
| `PRISTINE` | `auto` | `west build -p` mode: `auto`, `always`, or `never` |
| `PRELOADED_BL33_BASE` | `0x80100000` | Zephyr load address passed to ATF |
| `SD_CARD_SIZE_GB` | `1` | SD card size in GB (1–256). Layout: 16 MB FIP + remainder FAT. |

```bash
make qspi
make sd SD_CARD_SIZE_GB=8
```

The Zephyr board is fixed as `intel_socfpga_agilex5_socdk`. Flash device,
loader, ASX4 mode, and FIP offset (`0x03C00000`) are fixed in
`scripts/qspi_boot.pfg` and `scripts/qspi_helper.pfg`.

## Output files

Shared files in `output_files/`: `bl2.bin`, `bl2.hex`, `bl31.bin`, `fip.bin`,
`zephyr.bin`, `zephyr.elf`, `scm.txt`.

| Boot | Files from `make sd` / `make qspi` |
|---|---|
| SD | `sdcard.img`, `sdimage.tar.gz`, `sdimage.tar.gz.md5sum` |
| QSPI | (shared files only; no SD image) |

**QSPI / helper JIC** (`.jic` / `.map` / `.rpd`): see `scripts/README.md`.
Simics QSPI boot uses `zephyr_boot.rpd`, not the `.jic`.

## Design hardware description

Edit these design source files when the FPGA design changes.

| File | Role |
|---|---|
| `boards/custom_baseline_a55.overlay` | Declare FPGA soft IP (disabled by default) |
| `snippets/baseline-a55/` | Apply design overlay (`-S baseline-a55`) |
| `app/boards/intel_socfpga_agilex5_socdk.overlay` | App-only HPS enables |
| `app/prj.conf` | Application Kconfig |

Primary nodes come from Zephyr's upstream board DTS in the cloned tree:
`../zephyrproject/zephyr/boards/intel/socfpga/agilex5_socdk/intel_socfpga_agilex5_socdk.dts`.
The design overlay declares FPGA soft IP as `disabled`. Set `status = "okay"`
there when fabric soft IP is needed.

**System ID** is the shipped out-of-tree example: declare in
`boards/custom_baseline_a55.overlay` (enable with `status = "okay"` when used),
sources in `drivers/sysid/`, public API in `include/app/drivers/altera_sysid.h`,
and `CONFIG_ALTERA_SYSID=y` in `app/prj.conf`. See [Add a driver](#add-a-driver),
`drivers/README.md`, and `include/README.md`.

**Already okay in board DTS:** `uart0`, `gpio0`, `gpio1`.

**Enabled in the app board overlay:**

| Node | Role |
|---|---|
| `timer0`, `timer1`, `timer2` | DesignWare timers (counter shell) |
| `qspi` | Cadence QSPI NOR (`flash0` child is already in the board DTS) |
| `sdmmc`/`mmc` | SD/MMC host and FatFs disk (`zephyr,sdmmc-disk`) |
| `dma0`, `dma1`, `sip_smc` | DMA and SiP SVC |

**Do not enable NAND** on this design (`&nand` / `CONFIG_FLASH_CDNS_NAND`).

## How to simulate binaries on Simics

Navigate to the design Simics Zephyr folder:

```bash
cd ../../simics/zephyr
./runsimics.sh <sd|qspi> [path of binaries]
run
```

`<path of binaries>` defaults to `../../software/zephyr/output_files`.

**Boot mode options**

- `sd` — uses `sdcard.img` and `bl2.bin` from the binaries path.
- `qspi` — uses `zephyr_boot.rpd` and `bl2.bin`. Create `zephyr_boot.rpd` first
  (see `scripts/README.md`); `make qspi` alone does not produce it.

**Example**

```bash
./runsimics.sh sd
run
```

```bash
./runsimics.sh qspi ../../software/zephyr/output_files
run
```

Put Simics on `PATH` before launching. The script patches absolute image paths
into the static scenarios under `sd_boot/` and `qspi_boot/`, deploys the Simics
project under `../../simics` when needed, then starts Simics. Type `run` at the
Simics prompt.

## Steps to create QSPI / helper JIC images

Follow steps mentioned in `scripts/README.md`.

## Steps to program hardware

1. Build images (`make sd` or `make qspi`).
2. Create the matching `.jic` (see `scripts/README.md`).
3. Program the JIC with Quartus Programmer, for example:

```bash
quartus_pgm -c 1 -m jtag -o "p;output_files/zephyr_boot.jic"
# SD boot uses the FSBL-only JIC:
quartus_pgm -c 1 -m jtag -o "p;output_files/zephyr_boot_sd.jic"
```

4. **SD boot only:** write `output_files/sdcard.img` to the SD card before power-on.
5. Power-cycle the board and watch UART0.

## Customize your design

### Application (`app/`)

This design always builds `app/`. To extend it:

1. Put a `.c` file in `app/src/` and list it in `app/CMakeLists.txt`.
2. Add any Kconfig symbols it needs to `app/prj.conf`.
3. Run `make build`.

`app/CMakeLists.txt` lists application sources explicitly. The design overlay,
app board overlay, and `app/prj.conf` always apply.

### Add a driver

1. Create `drivers/<name>/` with the `.c` file, `CMakeLists.txt`, and `Kconfig`.
2. Put the public header in `include/app/drivers/<name>.h`.
3. Register it from `drivers/CMakeLists.txt` with
   `add_subdirectory_ifdef(CONFIG_<NAME> <name>)`.
4. `rsource` the driver Kconfig from `drivers/Kconfig`.
5. Add a binding under `dts/bindings/` if needed (e.g. `dts/bindings/sysid/`).
6. Declare the node in `boards/custom_baseline_a55.overlay` (set
   `status = "okay"` when the soft IP is used).
7. Enable `CONFIG_<NAME>=y` in `app/prj.conf`.

Shipped example: `drivers/sysid/` + `include/app/drivers/altera_sysid.h`.
See `drivers/README.md` and `include/README.md`.

### Add a library

1. Create `lib/<name>/` with the `.c` file, `CMakeLists.txt`, and `Kconfig`.
2. Put the public header in `include/app/lib/<name>.h`.
3. Register it from `lib/CMakeLists.txt` with
   `add_subdirectory_ifdef(CONFIG_<NAME> <name>)`.
4. `rsource` the library Kconfig from `lib/Kconfig`.
5. Enable `CONFIG_<NAME>=y` in `app/prj.conf`.
6. Include it from the app as `#include <app/lib/<name>.h>`.

Shipped sample: `lib/custom_lib/` + `include/app/lib/custom_lib.h`
(`CONFIG_CUSTOM_LIB`). See `lib/README.md` and `include/README.md`.

### Edit the design overlay

Update `boards/custom_baseline_a55.overlay` when the FPGA soft IP address map
changes. It overlays the upstream board DTS in
`../zephyrproject/zephyr/boards/intel/socfpga/agilex5_socdk/intel_socfpga_agilex5_socdk.dts`.
The build applies design soft IP via `-S baseline-a55`. From the west
workspace (`software/`):

```bash
west build -b intel_socfpga_agilex5_socdk -S baseline-a55 zephyr/app
```

(`make` / `build.sh` pass that flag for you.) See
[Design hardware description](#design-hardware-description).

### Application Kconfig

Put application and peripheral `CONFIG_...` options in `app/prj.conf`.

### Add a patch to Zephyr or ATF

1. In the Zephyr or TF-A git tree, commit the change.
2. Create the patch with `git format-patch -1 --stdout HEAD`.
3. Save it as `patches/zephyr/NNNN-<component>-<summary>.patch` or
   `patches/atf/NNNN-<component>-<summary>.patch`.
4. Use a zero-padded number. Example: `patches/zephyr/0010-zephyr-uart-baud.patch`.

Patches are applied in file-name order before the build. An empty directory is
skipped. A patch that does not apply stops the build.

## Folder layout

```text
app/          Application sources, prj.conf, boards/<BOARD>.overlay
boards/       Design overlay (custom_baseline_a55.overlay)
snippets/     Zephyr snippets (baseline-a55 → design overlay)
drivers/      Out-of-tree drivers (and Kconfig); see drivers/README.md
dts/bindings/ Out-of-tree bindings (e.g. bindings/sysid/)
include/      Public headers under include/app/{lib,drivers}/; see include/README.md
lib/          Out-of-tree libraries (lib/<name>/); see lib/README.md
patches/      Optional Zephyr and ATF patches
scripts/      Image packaging and PFG files
.toolchain/   Downloaded Arm GNU toolchain and Zephyr SDK
zephyr/       Out-of-tree module metadata (module.yml)
west.yml      West manifest
```

Fetched next to this folder (under `software/`, git-ignored): `zephyrproject/`,
`modules/`, `bootloader/`, `.west/`.

Simics launch script: `../../simics/zephyr/runsimics.sh`.
