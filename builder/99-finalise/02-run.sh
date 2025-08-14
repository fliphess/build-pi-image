#!/usr/bin/env bash
# Set PARTUUID
#
# This stage in the build updates the UUID of the root and boot filesystem in the /etc/fstab.
#
set -e -u -o pipefail

# Enable debug mode when given
if [[ "${*}" =~ --debug ]]; then
    set -x
fi

# shellcheck source=/dev/null
source library.sh || exit 1
# shellcheck source=/dev/null
source /config || exit 1

#
# Placeholder variables
#
declare TARGET_IMAGE_FILENAME="${TARGET_IMAGE_FILENAME:-}"

if [[ "${*}" =~ --qemu ]]; then
    TARGET_IMAGE_FILENAME="${TARGET_IMAGE_FILENAME}-qemu"
    log::info "QEMU is enabled, using filename: ${TARGET_IMAGE_FILENAME}"
fi

#
# Set location to image file
#
declare TARGET_IMAGE_FILE="/build/${TARGET_IMAGE_FILENAME}.img"

#
# Retrieve image id from image file
#
IMGID="$(dd if="${TARGET_IMAGE_FILE}" skip=440 bs=1 count=4 2>/dev/null | xxd -e | cut -f 2 -d' ')"

BOOT_PARTUUID="${IMGID}-01"
ROOT_PARTUUID="${IMGID}-02"

#
# Update fstab with image id settings for both partitions
#
target::replace "BOOTDEV" "PARTUUID=${BOOT_PARTUUID}" "/build/image/etc/fstab"
target::replace "ROOTDEV" "PARTUUID=${ROOT_PARTUUID}" "/build/image/etc/fstab"

#
# Update cmdline with the ROOT partition
#
target::replace "ROOTDEV" "PARTUUID=${ROOT_PARTUUID}" "/build/image/boot/firmware/cmdline.txt"
