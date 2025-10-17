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


declare -a enabled_services=(
    growfs-home.service
    NetworkManager.service
    rfkill-unblock.service
    ssh.service
    sshd-keygen.service
    tmp.mount
    zramswap.service
)

declare -a disabled_services=(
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


function services::enable() {
    builder::on_chroot /build/rootfs <<-EOF
        systemctl is-enabled --quiet ${1} || systemctl enable --no-reload ${1}
EOF
}


function services::disable() {
    builder::on_chroot /build/rootfs <<-EOF
        systemctl is-enabled --quiet ${1} && systemctl disable --no-reload ${1}
        systemctl mask ${1}
EOF
}


function services::main() {
    #
    # Enable services
    #
    log::debug "Enable used common services"

    for service in "${enabled_services[@]}"; do
        log::info "Enabling service: ${service}"

        services::enable "${service}"
    done

    #
    # Disable services
    #
    log::debug "Disable unused common services"

    for service in "${disabled_services[@]}"; do
        log::info "Disabling and masking service ${service}"

        services::disable "${service}"
    done
}

services::main "${@}"
