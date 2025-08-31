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

function services::main() {
    ############################################################################
    # Enable services                                                          #
    ############################################################################

    log::debug "Enable services"
    local -a enabled=(
        growfs-home.service
        NetworkManager.service
        rfkill-unblock.service
        ssh.service
        sshd-keygen.service
        tmp.mount
        zramswap.service
    )

    for service in "${enabled[@]}"; do
        builder::on_chroot /build/rootfs <<-EOF
            systemctl is-enabled --quiet ${service} || systemctl enable --no-reload ${service}
EOF
    done

    ############################################################################
    # Disable services                                                         #
    ############################################################################

    log::debug "Disable unused common services"

    local -a disabled=(
        apt-daily-upgrade.service
        apt-daily-upgrade.timer
        apt-daily.service
        apt-daily.timer
        dhcpcd.service
        NetworkManager-wait-online.service
        regenerate_ssh_host_keys.service
        rsyslog.service
        systemd-resolved.service
        systemd-networkd.service
        systemd-networkd.socket
        systemd-networkd-wait-online.service
        systemd-networkd-wait-online@.service
    )

    for service in "${disabled[@]}"; do
        builder::on_chroot /build/rootfs <<-EOF
            systemctl is-enabled --quiet ${service} && systemctl disable --no-reload ${service}
            systemctl mask ${service}
EOF
    done
}

services::main "${@}"

################################################################################
#                                                                              #
################################################################################
