# Debian HOWTO for SoCFPGA

This document provides instructions on how to put together an SD card
image for Agilex 5 to run debian.

## Running the script

Run **mk_debian_sd.sh** to build all components (ATF, U-Boot, kernel) and to
assemble an SD card image with the debian root file system

run **./mk_debian_sd.sh -h** to see options.

## Recommendations and Assumptions

We recommend running the script on Ubuntu 22.04 or later. The script requires
the following packages to be installed prior to running the script:

build-essential, bison, flex, guestfs-tools, u-boot-tools, python3-setuptools,
python3-dev, libssl-dev, bc, qemu-user-static, xz-utils, wget, curl, swig

This can be achieved via:

    sudo apt update
    sudo apt install -y build-essential bison flex \
        guestfs-tools u-boot-tools \
        python3-setuptools python3-dev \
        libssl-dev bc qemu-user-static \
        xz-utils wget curl swig git \
        systemd-timesyncd

Also, the utility 'guestfish' requires access to the machine's kernel file,
located in /boot on Ubuntu. Make sure this file is readable by all users.
Otherwise, the guestfish command 'run' will fail.

## Post install

board_id:
The image built is assuming a board_id value of 0. But in the case your board
has a different board_id value, you can specify BOARD_ID=<n> in debconf.sh file.

After logging in, check that NTP has set the clock:
  timedatectl show
If it reports NTPSynchronized=no, NTP is not working (often a firewall
issue). Set the date manually, for example:
  date -s '2026-06-22 12:00:00'

Without the correct NTP, debian features such as "apt update" or "apt install"
will not be able to run.
