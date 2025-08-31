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

################################################################################
#                                                                              #
################################################################################

function partuuid::main() {

    ############################################################################
    # Retrieve image id from image file                                        #
    ############################################################################

    log::debug "Getting image id from mounted image file"

    IMGID="$( \
        dd if=/build/image.img skip=440 bs=1 count=4 2>/dev/null \
            | xxd -e \
            | cut -f 2 -d ' ' \
    )"

    ############################################################################
    # Set partition UIID                                                       #
    ############################################################################

    log::debug "Setting partition uuids for filesystems"

    BOOT_PARTUUID="${IMGID}-01"
    ROOT_PARTUUID="${IMGID}-02"
    DATA_PARTUUID="${IMGID}-03"

    ############################################################################
    # Update fstab with image id settings for both partitions                  #
    ############################################################################

    log::debug "Update fstab file with image id settings for both partitions"

    target::replace "BOOTDEV" \
        "PARTUUID=${BOOT_PARTUUID}" \
        "/build/image/etc/fstab"

    target::replace "ROOTDEV" \
        "PARTUUID=${ROOT_PARTUUID}" \
        "/build/image/etc/fstab"

    target::replace "DATADEV" \
        "PARTUUID=${DATA_PARTUUID}" \
        "/build/image/etc/fstab"

    ############################################################################
    # Update cmdline with the ROOT partition                                   #
    ############################################################################

    log::debug "Update cmdline.txt with the root partition"

    target::replace "ROOTDEV" \
        "PARTUUID=${ROOT_PARTUUID}" \
        "/build/image/boot/firmware/cmdline.txt"

}

partuuid::main "${@}"

################################################################################
#                                                                              #
################################################################################
