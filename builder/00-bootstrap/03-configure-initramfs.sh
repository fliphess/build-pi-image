#!/usr/bin/env bash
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

function initramfs::main() {

    ############################################################################
    # Configure initramfs-tools                                                #
    ############################################################################

    if [[ -f /build/rootfs/etc/initramfs-tools/update-initramfs.conf ]]; then
        log::debug "Tuning initramfs"

        sed -i 's/^update_initramfs=.*/update_initramfs=no/' \
            /build/rootfs/etc/initramfs-tools/update-initramfs.conf
    fi

    ############################################################################
    # Configure kernel-img                                                     #
    ############################################################################

    if [[ ! -f /build/rootfs/etc/kernel-img.conf ]]; then
        log::debug "Tuning kernel settings"

        echo "do_symlinks=0" >/build/rootfs/etc/kernel-img.conf
    fi

    rm -f /build/rootfs/{vmlinuz,initrd.img}*

}

initramfs::main "${@}"

################################################################################
#                                                                              #
################################################################################
