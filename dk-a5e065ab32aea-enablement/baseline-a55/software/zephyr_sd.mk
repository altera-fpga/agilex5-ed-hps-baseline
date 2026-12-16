# Copyright (c) 2026 Altera Corporation
# SPDX-License-Identifier: Apache-2.0
#
# Zephyr SD build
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

ifeq ($(strip $(REVISION)),)
$(error ERROR: REVISION was not set. Pass REVISION=<revision> on the command line)
endif

ifeq ($(strip $(INSTALL_ROOT_BINARIES)),)
$(error ERROR: INSTALL_ROOT_BINARIES was not defined before zephyr_sd.mk was parsed)
endif

ZEPHYR_DIR := $(THIS_MK_DIR)zephyr
ZEPHYR_OUT := $(ZEPHYR_DIR)/output_files
ZEPHYR_SD_IMAGE := $(ZEPHYR_OUT)/sdcard.img
ZEPHYR_SD_BL2 := $(ZEPHYR_OUT)/bl2.hex
ZEPHYR_SD_JIC := $(ZEPHYR_OUT)/zephyr_boot_sd.jic
ZEPHYR_SD_PFG := $(ZEPHYR_DIR)/scripts/qspi_helper.pfg
# Quartus SOF for this design revision (path relative to the design directory).
ZEPHYR_SOF := output_files/$(REVISION).sof

.PHONY: clean-sw
clean-sw:
	$(MAKE) -C $(ZEPHYR_DIR) clean
	rm -f output_files/$(REVISION)_zephyr_sd.sof
	rm -f $(ZEPHYR_SD_JIC) $(ZEPHYR_OUT)/zephyr_boot_sd.map $(ZEPHYR_OUT)/zephyr_boot_sd.rpd
	rm -f $(ZEPHYR_OUT)/ghrd.sof $(ZEPHYR_OUT)/*_hps_auto.sof $(ZEPHYR_OUT)/qspi_helper.pfg

.PHONY: build-sw
build-sw: $(ZEPHYR_SD_IMAGE) $(ZEPHYR_SD_JIC) output_files/$(REVISION)_zephyr_sd.sof

# Build sdcard.img, bl2.hex, and related binaries under software/zephyr/.
$(ZEPHYR_SD_IMAGE):
	$(MAKE) -C $(ZEPHYR_DIR) sd

# Embed bl2.hex as the HPS FSBL in the design SOF.
output_files/%_zephyr_sd.sof: output_files/%.sof $(ZEPHYR_SD_IMAGE)
	@test -s $(ZEPHYR_SD_BL2) || { echo "ERROR: missing $(ZEPHYR_SD_BL2)" >&2; exit 1; }
	quartus_pfg -c -o hps_path=$(ZEPHYR_SD_BL2) $< $@

# Build zephyr_boot_sd.jic from the design SOF and bl2.hex (qspi_helper.pfg).
$(ZEPHYR_SD_JIC): $(ZEPHYR_SOF) $(ZEPHYR_SD_IMAGE) $(ZEPHYR_SD_PFG)
	@test -s $(ZEPHYR_SD_BL2) || { echo "ERROR: missing $(ZEPHYR_SD_BL2)" >&2; exit 1; }
	mkdir -p $(ZEPHYR_OUT)
	cp -f $(ZEPHYR_SOF) $(ZEPHYR_OUT)/ghrd.sof
	cp -f $(ZEPHYR_SD_PFG) $(ZEPHYR_OUT)/qspi_helper.pfg
	cd $(ZEPHYR_OUT) && quartus_pfg -c qspi_helper.pfg
	@test -f $(ZEPHYR_SD_JIC) || { \
		echo "ERROR: missing $(ZEPHYR_SD_JIC) after quartus_pfg." >&2; \
		exit 1; \
	}

ZEPHYR_SD_INSTALL_FILES := \
	$(INSTALL_ROOT_BINARIES)/software/zephyr_sd/sdcard.img \
	$(INSTALL_ROOT_BINARIES)/software/zephyr_sd/bl2.hex \
	$(INSTALL_ROOT_BINARIES)/software/zephyr_sd/zephyr_boot_sd.jic \
	$(INSTALL_ROOT_BINARIES)/$(REVISION)_zephyr_sd.sof

.PHONY: install-sw
install-sw: $(ZEPHYR_SD_INSTALL_FILES)

$(INSTALL_ROOT_BINARIES)/software/zephyr_sd/sdcard.img: $(ZEPHYR_SD_IMAGE)
	mkdir -p $(dir $@)
	cp -f $(ZEPHYR_SD_IMAGE) $@

$(INSTALL_ROOT_BINARIES)/software/zephyr_sd/bl2.hex: $(ZEPHYR_SD_IMAGE)
	mkdir -p $(dir $@)
	cp -f $(ZEPHYR_SD_BL2) $@

$(INSTALL_ROOT_BINARIES)/software/zephyr_sd/zephyr_boot_sd.jic: $(ZEPHYR_SD_JIC)
	mkdir -p $(dir $@)
	cp -f $(ZEPHYR_SD_JIC) $@

$(INSTALL_ROOT_BINARIES)/$(REVISION)_zephyr_sd.sof: output_files/$(REVISION)_zephyr_sd.sof
	mkdir -p $(dir $@)
	cp -f $< $@
