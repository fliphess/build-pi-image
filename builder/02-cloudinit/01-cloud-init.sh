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

# Placeholder variables
declare TARGET_ARCH="${TARGET_ARCH:-}"
declare TARGET_DISABLE_CLOUDINIT="${TARGET_DISABLE_CLOUDINIT:-0}"
declare TARGET_DIST_NAME="${TARGET_DIST_NAME:-}"
declare TARGET_DIST_REPO="${TARGET_DIST_REPO:-}"
declare TARGET_HOSTNAME="${TARGET_HOSTNAME:-}"
declare TARGET_RELEASE="${TARGET_RELEASE:-}"
declare TARGET_TIMEZONE="${TARGET_TIMEZONE:-}"
declare TARGET_USER_NAME="${TARGET_USER_NAME:-}"
declare TARGET_USER_PASS="${TARGET_USER_PASS:-}"
declare TARGET_USER_SSH_PUBKEY="${TARGET_USER_SSH_PUBKEY:-}"
declare TARGET_USER_PASSWORD_HASH

declare WPA_COUNTRY="${WPA_COUNTRY:-}"
declare WPA_SSID="${WPA_SSID:-}"
declare WPA_PASSWORD="${WPA_PASSWORD:-}"
declare WPA_PASSWORD_ENCRYPTED="${WPA_PASSWORD_ENCRYPTED:-}"

################################################################################
# Disable cloud-init if disabled in config                                     #
################################################################################

if [[ "${TARGET_DISABLE_CLOUDINIT}" == "1" ]]; then
    touch "/build/rootfs/etc/cloud/cloud-init.disabled"
    exit 0
fi

################################################################################
#                                                                              #
################################################################################

function cloudinit::main() {

    log::debug "Configuring cloud-init"

    ############################################################################
    # If configured: Set wifi password                                         #
    ############################################################################

    if [[ -n "${WPA_COUNTRY}" ]] &&
        [[ -n "${WPA_SSID}" ]] &&
        { [[ -n "${WPA_PASSWORD}" ]] || [[ -n "${WPA_PASSWORD_ENCRYPTED}" ]]; }; then

        log::debug "Setup network-config"

        # Copy network config in place
        install -m 700 files/network-config "/build/rootfs/boot/firmware/"

        install -m 600 -D -t \
            /build/rootfs/lib/netplan/ \
            files/00-network-manager-all.yaml

        if [[ -z "${WPA_PASSWORD_ENCRYPTED}" ]]; then
            log::debug "Encrypting WPA password"

            WPA_PASSWORD_ENCRYPTED="$(
                wpa_passphrase "${WPA_SSID}" "${WPA_PASSWORD}" |
                    grep psk= |
                    grep -vE '#psk' |
                    cut -d'=' -f 2
            )"
        fi

        # Update password and ssid in config
        log::debug "Updating wifi credentials"

        target::replace WPA_SSID "${WPA_SSID}" \
            /build/rootfs/boot/firmware/network-config

        target::replace WPA_PASSWORD "${WPA_PASSWORD_ENCRYPTED}" \
            /build/rootfs/boot/firmware/network-config

        target::replace WPA_COUNTRY "${WPA_COUNTRY}" \
            /build/rootfs/boot/firmware/network-config
    fi

    ############################################################################
    # Install cloud-init data files                                            #
    ############################################################################

    log::debug "Installing and updating variables in user-data and meta-data"

    install -m 700 files/user-data /build/rootfs/boot/firmware/
    install -m 700 files/meta-data /build/rootfs/boot/firmware/

    target::replace TARGET_ARCH "${TARGET_ARCH}" \
        /build/rootfs/boot/firmware/meta-data

    target::replace TARGET_RELEASE "${TARGET_RELEASE}" \
        /build/rootfs/boot/firmware/meta-data

    target::replace TARGET_DIST_NAME "${TARGET_DIST_NAME}" \
        /build/rootfs/boot/firmware/meta-data

    target::replace TARGET_DIST_REPO "${TARGET_DIST_REPO}" \
        /build/rootfs/boot/firmware/meta-data

    target::replace TARGET_HOSTNAME "${TARGET_HOSTNAME}" \
        /build/rootfs/boot/firmware/meta-data

    target::replace TARGET_TIMEZONE "${TARGET_TIMEZONE}" \
        /build/rootfs/boot/firmware/meta-data

    ############################################################################
    # Set timezone                                                             #
    ############################################################################

    target::replace TARGET_TIMEZONE "${TARGET_TIMEZONE}" \
        /build/rootfs/boot/firmware/user-data

    ############################################################################
    # Set hostname                                                             #
    ############################################################################

    target::replace TARGET_HOSTNAME "${TARGET_HOSTNAME}" \
        /build/rootfs/boot/firmware/user-data

    ############################################################################
    # Generate password hash                                                   #
    ############################################################################

    log::debug "Updating cloud-init user accounts config"

    # Get or set the password hash for the user account
    TARGET_USER_PASSWORD_HASH="${TARGET_USER_PASSWORD_HASH:-"$(
        mkpasswd --method=SHA-512 --rounds=500000 --stdin <<<"${TARGET_USER_PASS}"
    )"}"

    ############################################################################
    # Update user in cloud-init user config                                    #
    ############################################################################

    target::replace TARGET_USER_NAME "${TARGET_USER_NAME}" \
        /build/rootfs/boot/firmware/user-data

    target::replace TARGET_USER_PASSWORD_HASH "${TARGET_USER_PASSWORD_HASH}" \
        /build/rootfs/boot/firmware/user-data

    target::replace TARGET_USER_SSH_PUBKEY "${TARGET_USER_SSH_PUBKEY}" \
        /build/rootfs/boot/firmware/user-data

    ############################################################################
    # Install cloud-init configuration                                         #
    ############################################################################

    log::debug "Updating cloud-init configuration in /etc/cloud"

    install -m 644 files/cloud.cfg \
        /build/rootfs/etc/cloud/

    install -m 644 files/cloud.cfg.d/* \
        /build/rootfs/etc/cloud/cloud.cfg.d/

    install -m 644 files/cloud-init.service \
        /build/rootfs/lib/systemd/system/cloud-init.service

}

cloudinit::main "${@}"

################################################################################
#                                                                              #
################################################################################
