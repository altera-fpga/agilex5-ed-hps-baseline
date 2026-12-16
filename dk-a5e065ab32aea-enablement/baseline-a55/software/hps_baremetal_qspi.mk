# HPS Baremetal Enablement - DDR, QSPI boot
# Required inputs: REVISION, INSTALL_ROOT_BINARIES
# Entry targets: clean-sw, build-sw, install-sw

THIS_MK_ABSPATH := $(abspath $(lastword $(MAKEFILE_LIST)))
THIS_MK_DIR := $(dir $(THIS_MK_ABSPATH))

# Enable pipefail for all commands
SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c

# Enable second expansion
.SECONDEXPANSION:

# Clear all built in suffixes
.SUFFIXES:

# Inputs validation
ifeq ($(strip $(REVISION)),)
$(error ERROR: REVISION was not set. Pass REVISION=<revision> on the command line)
endif

ifeq ($(strip $(INSTALL_ROOT_BINARIES)),)
$(error ERROR: INSTALL_ROOT_BINARIES was not defined before hps_baremetal_qspi.mk was parsed)
endif

# Derived variables
BAREMETAL_SRC_DIR := software/hps_baremetal/baremetal_ddr
# build.sh (BOOT_SOURCE=qspi) produces build_qspi/hps_baremetal.elf plus the
# QSPI boot images in build_qspi/fpga_binaries/ (bl2.hex, fip.bin). The ELF is
# copied next to the sources as baremetal.elf.
BAREMETAL_BUILD_DIR := $(BAREMETAL_SRC_DIR)/build_qspi
BAREMETAL_BUILT_ELF := $(BAREMETAL_BUILD_DIR)/hps_baremetal.elf
BAREMETAL_OUT_NAME := baremetal.elf
# FPGA SOF produced by the Quartus compile, passed down as SOF_PATH.
BAREMETAL_SOF := output_files/$(REVISION).sof

# Clean target (clean-sw)
.PHONY: clean-sw
clean-sw:
	@echo "--- Cleaning HPS Baremetal (QSPI) ---"
	cd $(BAREMETAL_SRC_DIR) && rm -rf build_qspi $(BAREMETAL_OUT_NAME)

# Build target (build-sw)
.PHONY: build-sw
build-sw: $(BAREMETAL_SRC_DIR)/$(BAREMETAL_OUT_NAME)

# Depends on the key inputs (sources/config) and the FPGA SOF.
$(BAREMETAL_SRC_DIR)/$(BAREMETAL_OUT_NAME): \
		$(BAREMETAL_SRC_DIR)/main.c \
		$(BAREMETAL_SRC_DIR)/CMakeLists_qspi.txt \
		$(BAREMETAL_SRC_DIR)/build.sh \
		$(BAREMETAL_SOF)
	@echo "--- Building HPS Baremetal Source (QSPI) ---"
	cd $(BAREMETAL_SRC_DIR) && \
		SOF_PATH=$(abspath $(BAREMETAL_SOF)) \
		./build.sh qspi
	cp -f $(BAREMETAL_BUILT_ELF) $@

# Install target (install-sw)
BAREMETAL_INSTALL_ELF := \
	$(INSTALL_ROOT_BINARIES)/software/hps_baremetal/$(BAREMETAL_OUT_NAME)
.PHONY: install-sw
install-sw: $(BAREMETAL_INSTALL_ELF)

$(BAREMETAL_INSTALL_ELF): $(BAREMETAL_SRC_DIR)/$(BAREMETAL_OUT_NAME) | $(INSTALL_ROOT_BINARIES)
	@mkdir -p $(dir $@)
	cp -f $< $@
