# Define the Quartus project name
PROJECT_NAME := top

#Define the Quartus revision names
REVISION_NAMES := \
	ddrless \

# Define the base revision
BASE_REVISION := $(firstword $(REVISION_NAMES))

# Enable functional simulation
SIM_ENABLED := 1

# Disable strict validation of README.md (kit not yet in Quartus 26.3.1 kit list)
NO_ENFORCE_README_VALIDATION := 1

###############################################################################
# SW build-sw / install-sw FPGA deps.
define create_sw_build_install_targets
.PHONY: software-$(1)-build-sw
software-$(1)-build-sw: $(if $(filter $(1),ryo_linux_sd baremetal_qspi),,output_files/$(strip $(2)).sof) $(if $(filter $(1),ryo_linux_sd baremetal_qspi zephyr_qspi hps_baremetal hps_baremetal_ocram hps_debug),,output_files/$(strip $(2)).core.rbf)
	$$(MAKE) --no-print-directory -f software/$(1).mk \
		REVISION=$(strip $(2)) \
		INSTALL_ROOT_BINARIES=$$(INSTALL_ROOT_BINARIES) \
		INSTALL_ROOT_ARTIFACTS=$$(INSTALL_ROOT_ARTIFACTS) \
		RESTORE_INSTALL=$$(RESTORE_INSTALL) \
		build-sw

.PHONY: software-$(1)-install-sw
software-$(1)-install-sw: $(if $(filter $(1),ryo_linux_sd baremetal_qspi),,output_files/$(strip $(2)).sof) $(if $(filter $(1),ryo_linux_sd baremetal_qspi zephyr_qspi hps_baremetal hps_baremetal_ocram hps_debug),,output_files/$(strip $(2)).core.rbf) | $$(INSTALL_ROOT_BINARIES) $$(INSTALL_ROOT_ARTIFACTS)
	$$(MAKE) --no-print-directory -f software/$(1).mk \
		REVISION=$(strip $(2)) \
		INSTALL_ROOT_BINARIES=$$(INSTALL_ROOT_BINARIES) \
		INSTALL_ROOT_ARTIFACTS=$$(INSTALL_ROOT_ARTIFACTS) \
		RESTORE_INSTALL=$$(RESTORE_INSTALL) \
		install-sw
endef
