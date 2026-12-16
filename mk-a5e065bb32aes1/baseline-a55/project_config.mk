# Define the Quartus project name
PROJECT_NAME := top

#Define the Quartus revision names
REVISION_NAMES := \
	baseline_a55 \

# Define the base revision
BASE_REVISION := $(firstword $(REVISION_NAMES))

# Enable functional simulation
SIM_ENABLED := 1

# Disable strict validation of README.md (MK-A5E065BB32AES1 not yet in Quartus kit list)
NO_ENFORCE_README_VALIDATION := 1

include $(THIS_MK_DIR)/niosv_build.mk
$(foreach revision,$(REVISION_NAMES),$(eval output_files/prep-$(revision).done: nios_mem.hex | $(NIOSV_FW_TARGET)-install))

###############################################################################
# Core RBF after SOF.
CORE_RBF_INSTALL_DIR = $(or $(INSTALL_ROOT_BINARIES),$(THIS_MK_DIR)install/binaries)

define enable_core_rbf_for_revision
$(strip $(1))-build: output_files/$(strip $(1)).core.rbf
ifneq ($(RESTORE_INSTALL),1)
$(strip $(1))-install-sof: $(CORE_RBF_INSTALL_DIR)/$(strip $(1)).core.rbf
$(CORE_RBF_INSTALL_DIR)/$(strip $(1)).core.rbf: output_files/$(strip $(1)).core.rbf
	mkdir -p $$(dir $$@)
	cp -f $$< $$@
endif
endef
$(foreach revision,$(REVISION_NAMES),$(eval $(call enable_core_rbf_for_revision,$(revision))))

ifneq ($(RESTORE_INSTALL),1)
output_files/%.core.rbf: output_files/%.sof
ifneq ($(USE_ELAB_ONLY_FLOW),1)
	quartus_pfg -c $< $@ -o hps=ON -o hps_core_only=ON
else
	touch $@
endif
else
output_files/%.core.rbf: $(CORE_RBF_INSTALL_DIR)/%.core.rbf
	mkdir -p $(dir $@)
	cp $< $@
	@test -f $@ && echo "$@ found after restore!" || (echo "Error: $@ not found after restore!" && exit 1)
endif

###############################################################################
# SW build-sw / install-sw FPGA deps.
define create_sw_build_install_targets
.PHONY: software-$(1)-build-sw
software-$(1)-build-sw: $(if $(filter $(1),ryo_linux_sd baremetal_qspi),,output_files/$(strip $(2)).sof output_files/$(strip $(2)).core.rbf)
	$$(MAKE) --no-print-directory -f software/$(1).mk \
		REVISION=$(strip $(2)) \
		INSTALL_ROOT_BINARIES=$$(INSTALL_ROOT_BINARIES) \
		INSTALL_ROOT_ARTIFACTS=$$(INSTALL_ROOT_ARTIFACTS) \
		RESTORE_INSTALL=$$(RESTORE_INSTALL) \
		build-sw

.PHONY: software-$(1)-install-sw
software-$(1)-install-sw: $(if $(filter $(1),ryo_linux_sd baremetal_qspi),,output_files/$(strip $(2)).sof output_files/$(strip $(2)).core.rbf) | $$(INSTALL_ROOT_BINARIES) $$(INSTALL_ROOT_ARTIFACTS)
	$$(MAKE) --no-print-directory -f software/$(1).mk \
		REVISION=$(strip $(2)) \
		INSTALL_ROOT_BINARIES=$$(INSTALL_ROOT_BINARIES) \
		INSTALL_ROOT_ARTIFACTS=$$(INSTALL_ROOT_ARTIFACTS) \
		RESTORE_INSTALL=$$(RESTORE_INSTALL) \
		install-sw
endef
