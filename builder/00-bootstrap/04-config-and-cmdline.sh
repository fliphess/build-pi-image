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

function config::main() {

    ############################################################################
    # Create directory                                                         #
    ############################################################################

    log::debug "Create /boot/firmware directory"
    mkdir -p /build/rootfs/boot/firmware

    ############################################################################
    # Install cmdline.txt                                                      #
    ############################################################################

    log::debug "Installing cmdline.txt"

    declare -a cmdline=(
        "console=serial0,115200"
        "console=tty1"
        "root=ROOTDEV"
        "rootfstype=ext4"
        "fsck.repair=yes"
        "rootwait"
        "resize"
        "modules-load=dwc2"
        "cgroup_enable=cpuset"
        "cgroup_enable=memory"
        "cgroup_memory=1"
        "apparmor=1"
        "security=apparmor"
        "systemd.restore_state=0"
        "rfkill.default_state=1"
    )

    printf "%s" "${cmdline[*]}" >/build/cmdline.txt

    install -m 644 /build/cmdline.txt /build/rootfs/boot/firmware/

    ############################################################################
    # Install config.txt                                                       #
    ############################################################################

    log::debug "Installing config.txt"
    install -m 644 files/config.txt /build/rootfs/boot/firmware/

    ############################################################################
    # Symlink overlays,cmdline and config                                      #
    ############################################################################

    if [[ ! -L /build/rootfs/boot/overlays ]]; then
        log::debug "Symlinking overlays in /boot to /boot/firmware"

        ln -s firmware/overlays /build/rootfs/boot/overlays
    fi

    if [[ ! -L /build/rootfs/boot/cmdline.txt ]]; then
        log::debug "Symlinking cmdline.txt in /boot to /boot/firmware"

        ln -s firmware/cmdline.txt /build/rootfs/boot/cmdline.txt
    fi

    if [[ ! -L /build/rootfs/boot/config.txt ]]; then
        log::debug "Symlinking config.txt in /boot to /boot/firmware"

        ln -s firmware/config.txt /build/rootfs/boot/config.txt
    fi

}

config::main "${@}"

################################################################################
#                                                                              #
################################################################################
