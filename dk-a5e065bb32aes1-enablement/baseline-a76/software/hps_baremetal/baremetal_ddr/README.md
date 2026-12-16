# HPS Baremetal Hello World Example Design (DDR)

The HPS Baremetal Hello World Example Design showcases a minimal, bare-metal
application running on the Agilex 5 HPS. The program uses baseline-a76
as the hardware design and runs the following actions:

1. Initialize the UART (115200 baud) for console output
2. Initialize the clock manager
3. Initialize the GIC for interrupt handling
4. Print platform and version information
5. Continuously print a "Hello World" message once per second

This variant targets the **DDR** memory layout (`BUILD_MODE=DDR`): the
application is linked to execute from DDR. At boot, ATF (BL31) loads the
application into DDR and hands off control to it, rather than the application
running directly from the HPS on-chip RAM.

# Choosing a boot source (QSPI or SD)

The example is provided as two clean, single-boot-source references so you can
start from the one that matches your board's secondary boot source:

| Boot source | CMake file          | Make target                              | Produces                                          |
| ----------- | ------------------- | ---------------------------------------- | ------------------------------------------------- |
| QSPI        | `CMakeLists_qspi.txt` | `software-hps_baremetal_qspi-build-sw` | `baremetal.elf`, `bl2.hex`, `fip.bin`             |
| SD          | `CMakeLists_sd.txt`   | `software-hps_baremetal_sd-build-sw`   | `baremetal.elf`, `baremetal.hps.sd.img`, `fsbl_sd.sof` |

`build.sh` is the shared driver. It selects the boot source from its first
argument (or the `BOOT_SOURCE_TYPE` environment variable). There is no
`CMakeLists.txt` in the tree: `build.sh` stages the matching example
(`CMakeLists_qspi.txt` or `CMakeLists_sd.txt`) into the build directory as
`CMakeLists.txt` and configures from there, so each boot source stays a clean,
standalone file:

```bash
./build.sh qspi   # QSPI boot images (bl2.hex, fip.bin)
./build.sh sd     # SD card image + SD FSBL SOF
```

(With no argument it defaults to `qspi`.)

The ATF build machinery lives in the baremetal repo (`cmake/bm_boot.cmake`) and
provides the `atf-bl2-bl31-qspi` / `atf-bl2-bl31-sd` / `atf-fiptool` targets that
each `CMakeLists_*.txt` wires into a `fip.bin`.

## QSPI

The QSPI flow builds the boot images for QSPI flash (boot chain: ATF BL2 ->
ATF BL31 -> `baremetal.bin`) under `build_qspi/fpga_binaries/`: `bl2.hex`, the
HPS FSBL to embed into the SOF, and `fip.bin`, which carries BL31 and the
application. Use them with `quartus_pfg` and your board's flash layout to create
the flash image.

## SD

The SD flow uses the SD-variant ATF (`atf-bl2-bl31-sd`, built with
`MMC_DEVICE_TYPE=SD`) to produce a bootable SD card image
(`baremetal.hps.sd.img`), which `build.sh` writes with `python3` (standard
library only; no extra tools or root access needed). It also produces an SD FSBL
SOF (`fsbl_sd.sof`, embedding the SD `bl2.hex`) - the SOF programmed over JTAG
to boot the baremetal from the SD card. If `python3` is unavailable, the SD
image step is skipped with a warning (the ELF still builds).

# Build Steps

1. Enter the baseline-a76 folder

```bash
cd TOP_DIR/dk-a5e065bb32aes1-enablement/baseline-a76
```

2. Build the baremetal application for your chosen boot source

```bash
make software-hps_baremetal_qspi-build-sw     # QSPI
# or
make software-hps_baremetal_sd-build-sw       # SD
```

The artifacts (`baremetal.elf` for QSPI, plus `baremetal.hps.sd.img` and
`fsbl_sd.sof` for SD) appear under
`software/hps_baremetal/baremetal_ddr/` when building via the Make target (it
copies them from the per-boot-source `build_qspi/` or `build_sd/` directory).
Each target depends on the FPGA SOF (`output_files/<revision>.sof`), so the FPGA
is compiled first.

(Note: you can also run `./software/hps_baremetal/baremetal_ddr/build.sh qspi`
or `... sd` directly. Override the SOF with
`SOF_PATH=/path/to.sof ./build.sh qspi`.)

3. (Optional) Install the binary + boot image into the enablement output tree

```bash
make software-hps_baremetal_qspi-install-sw   # or ..._sd-install-sw
```

This step is only needed for the full baseline enablement/packaging flow; it
copies the produced artifacts into the shared output tree where downstream steps
collect software binaries. Skip it if you only need the artifacts locally.

4. Clean the build artifacts

```bash
make software-hps_baremetal_qspi-clean-sw     # or ..._sd-clean-sw
```

# Toolchain

The build requires an AArch64 GCC cross toolchain and CMake 3.14 or newer.
`build.sh` accepts either the `aarch64-none-linux-gnu` or `aarch64-none-elf`
GCC. Tools that are not found on your `PATH` are downloaded from their
open-source releases into this directory on first use (x86_64 Linux host):

- Arm GNU Toolchain 14.3.rel1 into `gcc-arm/`, from the
  [Arm GNU Toolchain downloads page](https://developer.arm.com/downloads/-/arm-gnu-toolchain-downloads).
- CMake 3.28.6 into `cmake-linux/`, from the
  [CMake releases page](https://github.com/Kitware/CMake/releases).

You can point the build at a specific toolchain by exporting `TOOLCHAIN_BIN`
before building:

```bash
export TOOLCHAIN_BIN=/path/to/<toolchain>/bin
make software-hps_baremetal_qspi-build-sw
```

The cross-compile setup lives in the baremetal repo
(`cmake/bm_toolchain.cmake`) and is included before `project()`, so a single
CMake configure pass is sufficient. The baremetal library and ATF source are
fetched automatically via CMake `FetchContent` during configuration.
