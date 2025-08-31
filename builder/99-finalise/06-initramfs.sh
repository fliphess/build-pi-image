#!/usr/bin/env bash
# shellcheck disable=SC2155
set -e -u -o pipefail

# Enable debug mode when given
if [[ "${*}" =~ --debug ]]; then
    set -x
fi

# shellcheck source=/dev/null
source library.sh || exit 1

# shellcheck source=/dev/null
source /config || exit 1

# Placeholders for global variables
declare TARGET_ARCH="${TARGET_ARCH:-}"
declare TARGET_RELEASE="${TARGET_RELEASE:-}"

################################################################################
#                                                                              #
################################################################################

function initramfs::main() {

    ############################################################################
    # Re-enable initramfs updates                                              #
    ############################################################################

    log::debug "Re-enable initramfs updates"

    if [[ -f /build/image/etc/initramfs-tools/update-initramfs.conf ]]; then

        sed -i 's/^update_initramfs=.*/update_initramfs=yes/' \
            /build/image/etc/initramfs-tools/update-initramfs.conf

        sed -i 's/^MODULES=.*/MODULES=most/' \
            /build/image/etc/initramfs-tools/initramfs.conf

        sed -i 's/^BUSYBOX=.*/BUSYBOX=y/' \
            /build/image/etc/initramfs-tools/initramfs.conf
    fi

    ############################################################################
    # Rebuild initramfs                                                        #
    ############################################################################

    log::debug "Updating initramfs"

    builder::on_chroot /build/image <<-EOF
        update-initramfs -k all -c

        if hash hardlink 2>/dev/null; then
            hardlink -t /usr/share/doc
        fi

        install -m 755 -o systemd-timesync -g systemd-timesync -d /var/lib/systemd/timesync/clock
        install -m 644 -o systemd-timesync -g systemd-timesync /dev/null /var/lib/systemd/timesync/clock
EOF

    ############################################################################
    # Move ld.so.preload back                                                  #
    ############################################################################

    if [[ ! "${*}" =~ --qemu ]]; then
        if [[ -e /build/image/etc/ld.so.preload.disabled ]]; then
            mv /build/image/etc/ld.so.preload.disabled /build/image/etc/ld.so.preload
        fi
    fi

}

initramfs::main "${@}"

################################################################################
#                                                                              #
################################################################################
