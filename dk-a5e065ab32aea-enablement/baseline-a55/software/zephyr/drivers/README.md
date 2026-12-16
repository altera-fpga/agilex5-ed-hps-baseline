# Drivers

Out-of-tree drivers for this design live here. Each driver has its own
subdirectory with sources and Kconfig. List sources explicitly in
`CMakeLists.txt` (no GLOB).

| Kind | Location |
|------|----------|
| Driver sources | `drivers/<name>/` |
| Public API | `include/app/drivers/<name>.h` |
| Private headers | `drivers/<name>/` (same directory as the `.c`) |

Public headers are exposed via `zephyr_include_directories(include)` in the
module root. See `include/README.md`.

Give each driver its own Kconfig symbol (default `n`) and gate the `.c` file
with that symbol so it stays out of the image until you enable it.

## How to add a driver

1. Create `drivers/<name>/` with the `.c` file, any private `.h` files,
   `CMakeLists.txt` (`zephyr_library()` / `zephyr_library_sources()`), and
   `Kconfig`.
2. Put the public header in `include/app/drivers/<name>.h`.
3. Register it from `drivers/CMakeLists.txt` with
   `add_subdirectory_ifdef(CONFIG_<NAME> <name>)`.
4. `rsource` the driver Kconfig from `drivers/Kconfig`.
5. Add a binding under `dts/bindings/` if needed (e.g. `dts/bindings/sysid/`).
6. Declare the DT node in `boards/custom_baseline_a55.overlay` (set
   `status = "okay"` when the soft IP is used).
7. Enable `CONFIG_<NAME>=y` in `app/prj.conf`.
8. Include the API as `#include <app/drivers/<name>.h>`.

## Example: System ID

`drivers/sysid/` and `include/app/drivers/altera_sysid.h` are a shipped
**example of an out-of-tree custom driver** for FPGA soft IP (compatible
`altr,sysid-1.0`). It is not an upstream Zephyr driver; it demonstrates the
pattern above.

To use it: set `CONFIG_ALTERA_SYSID=y`, declare `&fpga_sysid0` in
`boards/custom_baseline_a55.overlay`, and set `&fpga_sysid0` / `&fpga0` to
`status = "okay"`.

See [Add a driver](../README.md#add-a-driver) and
[include/README.md](../include/README.md).
