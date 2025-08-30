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

function homedir::main() {

    ############################################################################
    # Move homedirs to /data                                                   #
    ############################################################################

    log::debug "Move homedirs to /data"

    #
    # Create new home directory
    #
    install -v -m 711 -d /build/rootfs/data/home

    #
    # Move files is present
    #
    if compgen -G "/build/rootfs/home/*" >/dev/null; then
        mv -f /build/rootfs/home/* /build/rootfs/data/home/
    fi

    #
    # Sync
    #
    install -v -m 644 files/rsync-home.service \
        /build/rootfs/etc/systemd/system/rsync-home.service

    #
    # Create the mount file
    #
    install -v -m 644 files/home.mount \
        /build/rootfs/etc/systemd/system/home.mount

    #
    # Create automount file
    #
    install -v -m 644 files/home.automount \
        /build/rootfs/etc/systemd/system/home.automount

    #
    # Enable services
    #
    builder::on_chroot /build/rootfs <<-EOF
        systemctl enable home.mount
        systemctl enable home.automount
        systemctl enable rsync-home.service
EOF

}

homedir::main "${@}"

################################################################################
#                                                                              #
################################################################################
