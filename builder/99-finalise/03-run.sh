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

# Set the destination image file
declare image_file=/build/image.img

#
# Retrieve image id from image file
#
IMGID="$(dd if="${image_file}" skip=440 bs=1 count=4 2>/dev/null | xxd -e | cut -f 2 -d' ')"

# Set partition UIID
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
