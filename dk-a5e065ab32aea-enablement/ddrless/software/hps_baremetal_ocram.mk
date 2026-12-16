# HPS Baremetal Enablement - OCRAM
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
$(error ERROR: INSTALL_ROOT_BINARIES was not defined before hps_baremetal_ocram.mk was parsed)
endif

# Derived variables
BAREMETAL_OCRAM_SRC_DIR := software/hps_baremetal/baremetal_ocram
# build.sh produces build/hps_baremetal.elf and copies the JIC to baremetal.jic.
# This makefile copies the ELF to baremetal.elf.
BAREMETAL_OCRAM_BUILT_ELF := $(BAREMETAL_OCRAM_SRC_DIR)/build/hps_baremetal.elf
BAREMETAL_OCRAM_OUT_NAME := baremetal.elf
BAREMETAL_OCRAM_OUT_JIC := baremetal.jic

# Clean target (clean-sw)
.PHONY: clean-sw
clean-sw:
	@echo "--- Cleaning HPS Baremetal (OCRAM) ---"
	cd $(BAREMETAL_OCRAM_SRC_DIR) && rm -rf build $(BAREMETAL_OCRAM_OUT_NAME) $(BAREMETAL_OCRAM_OUT_JIC)

# Build target (build-sw)
.PHONY: build-sw
build-sw: $(BAREMETAL_OCRAM_SRC_DIR)/$(BAREMETAL_OCRAM_OUT_NAME)

$(BAREMETAL_OCRAM_SRC_DIR)/$(BAREMETAL_OCRAM_OUT_NAME): \
		$(BAREMETAL_OCRAM_SRC_DIR)/main.c \
		$(BAREMETAL_OCRAM_SRC_DIR)/CMakeLists.txt \
		$(BAREMETAL_OCRAM_SRC_DIR)/build.sh \
		output_files/$(REVISION).sof
	@echo "--- Building HPS Baremetal (OCRAM) ---"
	cd $(BAREMETAL_OCRAM_SRC_DIR) && ./build.sh
	cp -f $(BAREMETAL_OCRAM_BUILT_ELF) $@

# Install target (install-sw)
BAREMETAL_OCRAM_INSTALL_ELF := \
	$(INSTALL_ROOT_BINARIES)/software/hps_baremetal/baremetal_ocram/$(BAREMETAL_OCRAM_OUT_NAME)
BAREMETAL_OCRAM_INSTALL_JIC := \
	$(INSTALL_ROOT_BINARIES)/software/hps_baremetal/baremetal_ocram/$(BAREMETAL_OCRAM_OUT_JIC)

.PHONY: install-sw
install-sw: $(BAREMETAL_OCRAM_INSTALL_ELF) $(BAREMETAL_OCRAM_INSTALL_JIC)

$(BAREMETAL_OCRAM_INSTALL_ELF): $(BAREMETAL_OCRAM_SRC_DIR)/$(BAREMETAL_OCRAM_OUT_NAME) | $(INSTALL_ROOT_BINARIES)
	@mkdir -p $(dir $@)
	cp -f $< $@

$(BAREMETAL_OCRAM_INSTALL_JIC): $(BAREMETAL_OCRAM_SRC_DIR)/$(BAREMETAL_OCRAM_OUT_NAME) | $(INSTALL_ROOT_BINARIES)
	@mkdir -p $(dir $@)
	cp -f $(BAREMETAL_OCRAM_SRC_DIR)/$(BAREMETAL_OCRAM_OUT_JIC) $@
