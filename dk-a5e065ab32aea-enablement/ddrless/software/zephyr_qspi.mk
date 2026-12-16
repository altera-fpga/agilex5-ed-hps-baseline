# Zephyr Hello World QSPI JIC Build (ddrless OCRAM boot)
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
$(error ERROR: INSTALL_ROOT_BINARIES was not defined before zephyr_qspi.mk was parsed)
endif

# Derived variables
ZEPHYR_TOP_FOLDER  := software/zephyr
ZEPHYR_BIN_DIR     := $(ZEPHYR_TOP_FOLDER)/build/zephyr_build/fpga_binaries
ZEPHYR_BUILD_DONE  := $(ZEPHYR_BIN_DIR)/build.done

# Build outputs in $(ZEPHYR_BIN_DIR) delivered by install-sw
ZEPHYR_OUTPUT_FILES := \
	ddrless.sof \
	bl2.hex \
	bl31.hex \
	zephyr.hex \
	bl2_bl31_zephyr.hex \
	qspi_image.pfg \
	qspi_image.jic \
	qspi_image_jic.rpd \
	qspi_image_jic.map

# Inputs that must rebuild the stamp when changed
ZEPHYR_SRCS := \
	$(wildcard $(ZEPHYR_TOP_FOLDER)/hello-world-app/*.c) \
	$(wildcard $(ZEPHYR_TOP_FOLDER)/boards/*.overlay) \
	$(wildcard $(ZEPHYR_TOP_FOLDER)/patches/*.patch) \
	$(ZEPHYR_TOP_FOLDER)/CMakeLists.txt \
	$(ZEPHYR_TOP_FOLDER)/Kconfig \
	$(ZEPHYR_TOP_FOLDER)/prj.conf \
	$(ZEPHYR_TOP_FOLDER)/build.sh \
	$(ZEPHYR_TOP_FOLDER)/qspi_image.pfg \
	output_files/$(REVISION).sof

# Clean target (clean-sw)
# Removes only the west/CMake build tree so the next build re-runs.
# Keeps toolchain, venv, and zephyr-workspace under software/zephyr/build/
# Removes only the west/CMake build tree so the next build re-runs.
# Keeps toolchain, venv, and zephyr-workspace under software/zephyr/build/
.PHONY: clean-sw
clean-sw:
	@echo "--- Cleaning Zephyr QSPI build outputs ---"
	rm -rf $(ZEPHYR_TOP_FOLDER)/build/zephyr_build
	@echo "--- Cleaning Zephyr QSPI build outputs ---"
	rm -rf $(ZEPHYR_TOP_FOLDER)/build/zephyr_build

# Build target (build-sw)
.PHONY: build-sw
build-sw: $(ZEPHYR_BUILD_DONE)

$(ZEPHYR_BUILD_DONE): $(ZEPHYR_SRCS)
$(ZEPHYR_BUILD_DONE): $(ZEPHYR_SRCS)
	@echo "--- Building Zephyr QSPI JIC ---"
	cd $(ZEPHYR_TOP_FOLDER) && ./build.sh

# Install targets (install-sw)
ZEPHYR_INSTALL_DIR   := $(INSTALL_ROOT_BINARIES)/software/zephyr/hello_world_app
ZEPHYR_INSTALL_FILES := $(addprefix $(ZEPHYR_INSTALL_DIR)/,$(ZEPHYR_OUTPUT_FILES))

.PHONY: install-sw
install-sw: $(ZEPHYR_INSTALL_FILES)

$(ZEPHYR_INSTALL_FILES): $(ZEPHYR_INSTALL_DIR)/%: $(ZEPHYR_BUILD_DONE)
	mkdir -p $(dir $@)
	cp -f $(ZEPHYR_BIN_DIR)/$* $@
