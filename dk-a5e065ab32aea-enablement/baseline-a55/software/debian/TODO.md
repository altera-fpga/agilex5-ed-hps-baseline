# Debian TODO

This document highlights a TODO list for further enhancements to fully support
debian on SoCFPGA.

* Add script to build infrastructure for CI
* Scope commonalities with RYO, Ubuntu and other projects
* Configurability
  * Add support for more product families
  * Add support for more product variants, parameterizing the script
  * Add support to add more default packages during a build,
    https://muxup.com/2024q4/rootless-cross-architecture-debootstrap
  * Add support to use Linux style Kconfig for configuration
* Support for apt upgrade
* Add support for creating a custom debian package
* Add support to the cache coherency project
* Add option to overlay DTS to match the FPGA design
* Add option to enable custom kernel mode drivers
* Additional files in the filesystem
* Add option for ATF/U-Boot defconfig that matches an FPGA design

