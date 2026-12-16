# FreeRTOS HSMP Hello World QSPI Build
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
$(error ERROR: INSTALL_ROOT_BINARIES was not defined before freertos_hsmp_qspi.mk was parsed)
endif

FREERTOS_TOP_FOLDER := software/freertos
HSMP_HELLO_WORLD_FOLDER := $(FREERTOS_TOP_FOLDER)/hsmp-hello-world-app

# Build folder
BUILD_FOLDER := $(HSMP_HELLO_WORLD_FOLDER)/build

# The SMP image is an internal compatibility baseline for the HSMP board test.
SMP_REFERENCE_JIC := $(BUILD_FOLDER)/smp/fpga_binaries/qspi_image.jic
SMP_REFERENCE_RPD := $(BUILD_FOLDER)/smp/fpga_binaries/qspi_image_jic.rpd
HSMP_HELLO_WORLD_JIC := $(BUILD_FOLDER)/hsmp/fpga_binaries/qspi_image.jic
HSMP_HELLO_WORLD_RPD := $(BUILD_FOLDER)/hsmp/fpga_binaries/qspi_image_jic.rpd
HSMP_HELLO_WORLD_BUILD_DONE := $(BUILD_FOLDER)/build.done
HSMP_HELLO_WORLD_SOURCES := \
	$(HSMP_HELLO_WORLD_FOLDER)/CMakeLists.txt \
	$(HSMP_HELLO_WORLD_FOLDER)/build.sh \
	$(HSMP_HELLO_WORLD_FOLDER)/main.c \
	$(FREERTOS_TOP_FOLDER)/qspi_flash_image_agilex5_boot.pfg

.PHONY: clean-sw
clean-sw:
	rm -rf $(BUILD_FOLDER)
	git clean -fdx $(HSMP_HELLO_WORLD_FOLDER)

.PHONY: build-sw
build-sw: $(HSMP_HELLO_WORLD_BUILD_DONE)

$(HSMP_HELLO_WORLD_BUILD_DONE): output_files/$(REVISION).sof $(HSMP_HELLO_WORLD_SOURCES)
	$(HSMP_HELLO_WORLD_FOLDER)/build.sh

.PHONY: install-sw
install-sw: \
	$(INSTALL_ROOT_BINARIES)/$(HSMP_HELLO_WORLD_FOLDER)/smp_reference_qspi_image.jic \
	$(INSTALL_ROOT_BINARIES)/$(HSMP_HELLO_WORLD_FOLDER)/smp_reference_qspi_image_jic.rpd \
	$(INSTALL_ROOT_BINARIES)/$(HSMP_HELLO_WORLD_FOLDER)/hsmp_qspi_image.jic \
	$(INSTALL_ROOT_BINARIES)/$(HSMP_HELLO_WORLD_FOLDER)/hsmp_qspi_image_jic.rpd

$(INSTALL_ROOT_BINARIES)/$(HSMP_HELLO_WORLD_FOLDER)/smp_reference_qspi_image.jic: $(HSMP_HELLO_WORLD_BUILD_DONE)
	mkdir -p $(dir $@)
	cp -f $(SMP_REFERENCE_JIC) $@

$(INSTALL_ROOT_BINARIES)/$(HSMP_HELLO_WORLD_FOLDER)/smp_reference_qspi_image_jic.rpd: $(HSMP_HELLO_WORLD_BUILD_DONE)
	mkdir -p $(dir $@)
	cp -f $(SMP_REFERENCE_RPD) $@

$(INSTALL_ROOT_BINARIES)/$(HSMP_HELLO_WORLD_FOLDER)/hsmp_qspi_image.jic: $(HSMP_HELLO_WORLD_BUILD_DONE)
	mkdir -p $(dir $@)
	cp -f $(HSMP_HELLO_WORLD_JIC) $@

$(INSTALL_ROOT_BINARIES)/$(HSMP_HELLO_WORLD_FOLDER)/hsmp_qspi_image_jic.rpd: $(HSMP_HELLO_WORLD_BUILD_DONE)
	mkdir -p $(dir $@)
	cp -f $(HSMP_HELLO_WORLD_RPD) $@
