# all variables required
ATF_REPO="https://github.com/altera-fpga/arm-trusted-firmware.git"
ATF_REF="QPDS26.3.1_REL_BASELINE_PR"
UBOOT_REPO="https://github.com/altera-fpga/u-boot-socfpga.git"
UBOOT_REF="QPDS26.3.1_REL_BASELINE_PR"
LINUX_REPO="https://github.com/altera-fpga/linux-socfpga.git"
LINUX_REF="QPDS26.3.1_REL_BASELINE_PR"

# optional
UBOOT_ITS_FILE="uboot_script.its"
UBOOT_ITS_URL="https://raw.githubusercontent.com/altera-fpga/meta-altera-fpga/wrynose/meta-altera-bsp/recipes-bsp/u-boot/bootscr/${UBOOT_ITS_FILE}"
UBOOT_SCRIPT_FILE="uboot.txt"
UBOOT_SCRIPT_URL="https://raw.githubusercontent.com/altera-fpga/meta-altera-fpga/wrynose/meta-altera-bsp/recipes-bsp/u-boot/bootscr/${UBOOT_SCRIPT_FILE}"

FABRIC_RBF_FILE=
FABRIC_RBF_URL=

# FIT config board-${BOARD_ID}; used by the U-Boot script if unset in env
BOARD_ID=0
