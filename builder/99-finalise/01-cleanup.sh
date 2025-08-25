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
# Remove apt cacher configuration                                              #
################################################################################

log::debug "Removing apt-cacher configuration"
rm -f /build/rootfs/etc/apt/apt.conf.d/51cache

################################################################################
# Remove temporary apt sources file                                            #
################################################################################

log::debug "Removing temporary apt repositories"
rm -f /build/rootfs/etc/apt/sources.list.d/00-temp.list

################################################################################
# Remove apt lists files                                                       #
################################################################################

log::debug "Removing leftover apt lists and caches"
find /build/rootfs/var/lib/apt/lists/ -type f -delete

################################################################################
# Disable ld.so.preload                                                        #
################################################################################

if [[ -e /build/rootfs/etc/ld.so.preload ]]; then
    log::debug "Disabling LD preload configuration"

    mv /build/rootfs/etc/ld.so.preload /build/rootfs/etc/ld.so.preload.disabled
fi

################################################################################
# Remove leftover files                                                        #
################################################################################

declare -a remove_files_and_directories=(
    /boot/*-rpi-2712
    /boot/*-rpi-v8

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
)

for filename in "${remove_files_and_directories[@]}"; do
    rm -rf "/build/rootfs/${filename}"
done

################################################################################
# Set machine ID to uninitialized to signal firstboot
################################################################################

echo uninitialized >/build/rootfs/etc/machine-id

################################################################################
# Remove old log files
################################################################################

find /build/rootfs/var/log/ -type f -exec cp /dev/null {} \;

################################################################################
#                                                                              #
################################################################################
