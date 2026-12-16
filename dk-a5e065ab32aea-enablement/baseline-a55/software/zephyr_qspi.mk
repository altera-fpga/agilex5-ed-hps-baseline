# Copyright (c) 2026 Altera Corporation
# SPDX-License-Identifier: Apache-2.0
#
# Zephyr QSPI build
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
$(error ERROR: INSTALL_ROOT_BINARIES was not defined before zephyr_qspi.mk was parsed)
endif

ZEPHYR_DIR := $(THIS_MK_DIR)zephyr
ZEPHYR_OUT := $(ZEPHYR_DIR)/output_files
ZEPHYR_QSPI_FIP := $(ZEPHYR_OUT)/fip.bin
ZEPHYR_QSPI_BL2 := $(ZEPHYR_OUT)/bl2.hex
ZEPHYR_QSPI_JIC := $(ZEPHYR_OUT)/zephyr_boot.jic
ZEPHYR_QSPI_RPD := $(ZEPHYR_OUT)/zephyr_boot.rpd
ZEPHYR_QSPI_PFG := $(ZEPHYR_DIR)/scripts/qspi_boot.pfg
# Quartus SOF for this design revision (path relative to the design directory).
ZEPHYR_SOF := output_files/$(REVISION).sof

.PHONY: clean-sw
clean-sw:
	$(MAKE) -C $(ZEPHYR_DIR) clean
	rm -f $(ZEPHYR_QSPI_JIC) $(ZEPHYR_OUT)/zephyr_boot.map $(ZEPHYR_QSPI_RPD)
	rm -f $(ZEPHYR_OUT)/ghrd.sof $(ZEPHYR_OUT)/*_hps_auto.sof $(ZEPHYR_OUT)/qspi_boot.pfg

.PHONY: build-sw
build-sw: $(ZEPHYR_QSPI_JIC) $(ZEPHYR_QSPI_RPD)

# Build fip.bin, bl2.hex, and related binaries under software/zephyr/.
$(ZEPHYR_QSPI_FIP):
	$(MAKE) -C $(ZEPHYR_DIR) qspi

# Build zephyr_boot.jic and zephyr_boot.rpd from SOF, bl2.hex, and fip.bin.
$(ZEPHYR_QSPI_JIC): $(ZEPHYR_SOF) $(ZEPHYR_QSPI_FIP) $(ZEPHYR_QSPI_PFG)
	@test -s $(ZEPHYR_QSPI_BL2) || { echo "ERROR: missing $(ZEPHYR_QSPI_BL2)" >&2; exit 1; }
	mkdir -p $(ZEPHYR_OUT)
	cp -f $(ZEPHYR_SOF) $(ZEPHYR_OUT)/ghrd.sof
	cp -f $(ZEPHYR_QSPI_PFG) $(ZEPHYR_OUT)/qspi_boot.pfg
	cd $(ZEPHYR_OUT) && quartus_pfg -c qspi_boot.pfg
	@test -f $(ZEPHYR_QSPI_JIC) || { \
		echo "ERROR: missing $(ZEPHYR_QSPI_JIC) after quartus_pfg." >&2; \
		exit 1; \
	}
	@test -f $(ZEPHYR_QSPI_RPD) || { \
		echo "ERROR: missing $(ZEPHYR_QSPI_RPD) after quartus_pfg." >&2; \
		exit 1; \
	}

# zephyr_boot.rpd is written with zephyr_boot.jic by the rule above.
$(ZEPHYR_QSPI_RPD): $(ZEPHYR_QSPI_JIC)
	@test -f $@ || { echo "ERROR: missing $@" >&2; exit 1; }

.PHONY: install-sw
install-sw: \
	$(INSTALL_ROOT_BINARIES)/software/zephyr_qspi/zephyr_boot.jic \
	$(INSTALL_ROOT_BINARIES)/software/zephyr_qspi/zephyr_boot.rpd

$(INSTALL_ROOT_BINARIES)/software/zephyr_qspi/zephyr_boot.jic: $(ZEPHYR_QSPI_JIC)
	mkdir -p $(dir $@)
	cp -f $(ZEPHYR_QSPI_JIC) $@

$(INSTALL_ROOT_BINARIES)/software/zephyr_qspi/zephyr_boot.rpd: $(ZEPHYR_QSPI_RPD)
	mkdir -p $(dir $@)
	cp -f $(ZEPHYR_QSPI_RPD) $@
