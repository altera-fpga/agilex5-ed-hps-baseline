# Include

Public headers for this out-of-tree Zephyr module. The module root exposes
them with `zephyr_include_directories(include)`.

| Path | Use for |
|------|---------|
| `include/app/lib/<name>.h` | Library APIs (e.g. `custom_lib.h`) |
| `include/app/drivers/<name>.h` | Driver public APIs (e.g. `altera_sysid.h`) |

Private driver headers stay next to the sources under `drivers/<name>/`.

## How to add a header

1. Place the public `.h` under `include/app/lib/` or `include/app/drivers/`.
2. Implement the API in `lib/<name>/` or `drivers/<name>/`.
3. Include it from the app as `#include <app/lib/name.h>` or
   `#include <app/drivers/name.h>`.

## Examples

- `app/lib/custom_lib.h` — sample library API (`CONFIG_CUSTOM_LIB`).
- `app/drivers/altera_sysid.h` — System ID driver API (`CONFIG_ALTERA_SYSID`).

See [lib/README.md](../lib/README.md) and [drivers/README.md](../drivers/README.md).
