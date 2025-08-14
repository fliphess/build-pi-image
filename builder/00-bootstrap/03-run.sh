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
# Create directory
#
log::debug "Create /boot/firmware directory"
mkdir -p /build/rootfs/boot/firmware

#
# Symlink overlays
#
if [[ ! -L /build/rootfs/boot/overlays ]]; then
    log::debug "Symlinking /boot/overlays from firmware to /boot"
    ln -s firmware/overlays /build/rootfs/boot/overlays
fi

#
# Install cmdline.txt
#
log::debug "Installing cmdline.txt"
install -m 644 files/cmdline.txt /build/rootfs/boot/firmware/

#
# Install config.txt
#
log::debug "Installing config.txt"
install -m 644 files/config.txt /build/rootfs/boot/firmware/
