# Application

This folder is the custom Zephyr application for this design. Put application
sources here. List each `.c` file in `CMakeLists.txt` (no GLOB). `prj.conf` is
the application Kconfig fragment.

## Example

Add `src/hello.c`, list it in `CMakeLists.txt` with `target_sources(app PRIVATE ...)`,
then run `make build` from the parent directory.

See [Application (`app/`)](../README.md#application-app).
