# Libraries

Out-of-tree libraries for this design live here. Each library has its own
subdirectory with sources and Kconfig. List sources explicitly in that
subdirectory's `CMakeLists.txt` (no GLOB). Public APIs go under
`include/app/lib/`.

Gate each library with its own Kconfig symbol so it stays out of the image
until enabled.

## How to add a library

1. Create `lib/<name>/` with the `.c` file, `CMakeLists.txt`
   (`zephyr_library()` / `zephyr_library_sources()`), and `Kconfig`.
2. Put the public header in `include/app/lib/<name>.h`.
3. Register it from `lib/CMakeLists.txt` with
   `add_subdirectory_ifdef(CONFIG_<NAME> <name>)`.
4. `rsource` the library Kconfig from `lib/Kconfig`.
5. Enable `CONFIG_<NAME>=y` in `app/prj.conf`.
6. Include it from the app as `#include <app/lib/<name>.h>`.

`lib/Kconfig` is sourced from the module root `Kconfig` /
`zephyr/module.yml`.

## Example: custom_lib

`lib/custom_lib/` and `include/app/lib/custom_lib.h` are a shipped sample.
Enable with `CONFIG_CUSTOM_LIB=y` in `app/prj.conf`.

See [Add a library](../README.md#add-a-library).
