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

#
# Update to the latest version, clean, autoremove and purge
#
log::debug "Running cleanup and last package updates"

builder::on_chroot /build/rootfs <<EOF
apt-get update --allow-releaseinfo-change
apt-get -y dist-upgrade --auto-remove --purge
apt-get clean
EOF

#
# Remove apt cacher coniguration
#

log::debug "Removing apt-cacher configuration"
rm -f /build/rootfs/etc/apt/apt.conf.d/51cache

#
# Remove temporary apt sources file
#

log::debug "Removing temporary apt repositories"
rm -f /build/rootfs/etc/apt/sources.list.d/00-temp.list

#
# Remove apt lists files
#

log::debug "Removing leftover apt lists and caches"
find /build/rootfs/var/lib/apt/lists/ -type f -delete

#
# Disable ld.so.preload
#
if [[ -e /build/rootfs/etc/ld.so.preload ]]; then
    log::debug "Disabling LD preload configuration"

    mv /build/rootfs/etc/ld.so.preload /build/rootfs/etc/ld.so.preload.disabled
fi
