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

function cleanup::main() {
    ############################################################################
    # Disable ld.so.preload                                                    #
    ############################################################################

    if [[ -e /build/rootfs/etc/ld.so.preload ]]; then
        log::debug "Disabling LD preload configuration"

        mv /build/rootfs/etc/ld.so.preload /build/rootfs/etc/ld.so.preload.disabled
    fi

    ############################################################################
    # Symlink log files to /dev/null                                           #
    ############################################################################

    log::debug "Symlink files to dev null"

    local -a symlink=(
        "/dev/null:/var/log/apt/history.log"
        "/dev/null:/var/log/apt/term.log"
        "/dev/null:/var/log/dpkg.log"

    )

    local from to

    for line in "${symlink[@]}"; do
        from="$(cut -d: -f1 <<<"${line}")"
        to="$(cut -d: -f2 <<<"${line}")"

        ln -nsf "${from}" "/build/rootfs${to}"
    done

    ############################################################################
    # Remove leftover files                                                    #
    ############################################################################

    declare -a remove_files_and_directories=(
        /boot/*-rpi-2712
        /boot/*-rpi-v8

        /boot/config*
        /boot/initrd.img*
        /boot/System.map*
        /boot/vmlinuz*

        /root/.vnc/private.key
        /usr/bin/qemu-arm-static
        /usr/share/icons/*/icon-theme.cache

        /etc/apt/sources.list~
        /etc/apt/sources.list
        /etc/apt/keyrings/raspberrypi.pgp
        /etc/apt/trusted.gpg
        /etc/apt/trusted.gpg~
        /etc/network/interfaces.dpkg-old
        /etc/passwd-
        /etc/group-
        /etc/shadow-
        /etc/gshadow-
        /etc/subuid-
        /etc/subgid-
        /etc/ssh/ssh_host_*_key*
        /etc/vnc/updateid

        /var/cache/debconf/*-old
        /var/lib/dpkg/*-old
        /var/lib/dbus/machine-id
        /var/lib/man-db/auto-update
    )

    for filename in "${remove_files_and_directories[@]}"; do
        # shellcheck disable=SC2086
        rm -rf /build/rootfs/${filename}
    done

    ############################################################################
    # Set machine ID to uninitialized to signal firstboot                      #
    ############################################################################

    echo uninitialized >/build/rootfs/etc/machine-id

    cat /dev/null >/build/rootfs/var/log/wtmp
    cat /dev/null >/build/rootfs/var/log/lastlog

    ############################################################################
    # Remove old log files                                                     #
    ############################################################################

    find /build/rootfs/var/log/ -type f -exec cp /dev/null {} \;

}

cleanup::main "${@}"

################################################################################
#                                                                              #
################################################################################
