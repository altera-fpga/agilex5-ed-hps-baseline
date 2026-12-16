# Copyright (c) 2026 Altera Corporation
# SPDX-License-Identifier: Apache-2.0
#
# Build interface for the Zephyr software folder.
# local.env is sourced by the shell scripts, not by make.
# Default goal is build (same as bare `make`).

.PHONY: all help init build sd qspi info clean distclean

# Packaging / ATF options (make command line or environment).
BOOT ?= sd
SD_CARD_SIZE_GB ?= 1
PRISTINE ?= auto
PRELOADED_BL33_BASE ?= 0x80100000

# Forward make command-line / ?= defaults into build.sh (GSRD_* prefix).
export GSRD_PRISTINE := $(PRISTINE)
export GSRD_PRELOADED_BL33_BASE := $(PRELOADED_BL33_BASE)
export GSRD_SD_CARD_SIZE_GB := $(SD_CARD_SIZE_GB)

# Optional path overrides when set on the make command line.
ifeq ($(origin ZEPHYR_SDK_INSTALL_DIR),command line)
export GSRD_ZEPHYR_SDK_INSTALL_DIR := $(ZEPHYR_SDK_INSTALL_DIR)
endif
ifeq ($(origin ATF_TOOLCHAIN_DIR),command line)
export GSRD_ATF_TOOLCHAIN_DIR := $(ATF_TOOLCHAIN_DIR)
endif
ifeq ($(origin TOOLCHAIN_CACHE),command line)
export GSRD_TOOLCHAIN_CACHE := $(TOOLCHAIN_CACHE)
endif
ifeq ($(origin RYO_DIR),command line)
export GSRD_RYO_DIR := $(RYO_DIR)
endif
ifeq ($(origin PYTHON),command line)
export GSRD_PYTHON := $(PYTHON)
endif
ifeq ($(origin CROSS_COMPILE),command line)
export GSRD_CROSS_COMPILE := $(CROSS_COMPILE)
endif

.DEFAULT_GOAL := build

all: build

help:
	@echo "Command model:"
	@echo "  make              default goal = make build (BOOT=$(BOOT))"
	@echo "  make build        build images for BOOT=sd|qspi"
	@echo "  make sd           build SD boot images"
	@echo "  make qspi         build QSPI boot images"
	@echo "  make init         optional; never required (auto from build)"
	@echo "  make clean        remove build_* and generated output_files"
	@echo "  make distclean    clean + remove west workspace artifacts and .venv"
	@echo "  make info         print build settings"
	@echo ""
	@echo "Overrides:"
	@echo "  BOOT=sd|qspi (default: sd)"
	@echo "  SD_CARD_SIZE_GB= (1..256; default: 1)"
	@echo "  PRISTINE= PRELOADED_BL33_BASE="
	@echo "  ZEPHYR_SDK_INSTALL_DIR= ATF_TOOLCHAIN_DIR="
	@echo "  TOOLCHAIN_CACHE= RYO_DIR= PYTHON= CROSS_COMPILE="
	@echo ""
	@echo "Zephyr/ATF sources: west.yml"
	@echo "QSPI / helper JIC: see scripts/README.md"
	@echo "Simics / hardware: see README (../../simics/zephyr/runsimics.sh, quartus_pgm)."
	@echo "Zephyr Kconfig: edit app/prj.conf (or west build -t menuconfig)."
	@echo "Manual west (from software/):"
	@echo "  west build -b intel_socfpga_agilex5_socdk -S baseline-a55 zephyr/app"

init:
	@chmod +x build.sh scripts/*.sh 2>/dev/null || true
	./build.sh --init

build:
	@chmod +x build.sh scripts/*.sh 2>/dev/null || true
	./build.sh --boot="$(BOOT)"

sd:
	@chmod +x build.sh scripts/*.sh 2>/dev/null || true
	./build.sh --boot=sd

qspi:
	@chmod +x build.sh scripts/*.sh 2>/dev/null || true
	./build.sh --boot=qspi

info:
	@chmod +x build.sh scripts/*.sh 2>/dev/null || true
	./build.sh --info

clean:
	rm -rf build_sd build_qspi
	@if [ -f output_files/.gsrd_generated ]; then \
		while IFS= read -r f; do \
			[ -n "$$f" ] || continue; \
			rm -f "output_files/$$f"; \
		done < output_files/.gsrd_generated; \
	fi
	rm -f output_files/.gsrd_generated \
		output_files/.gsrd_bl2_boot \
		output_files/.bl2_boot_source
	rm -rf output_files

distclean: clean
	rm -rf .venv .pip-cache .tmp .toolchain
	# Also remove any leftover west trees under this folder.
	rm -rf .west src modules zephyrproject bootloader
	# West workspace artifacts under software/ (parent).
	rm -rf ../.west ../zephyrproject ../modules ../bootloader ../src
