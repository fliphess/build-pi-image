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
# Disable services                                                             #
################################################################################

function disable::main() {

    declare -a services=(
        smbd.service
        containerd.service
        docker.service
        docker.socket
        tailscaled.service
    )

    log::debug "Disabling start at boot for installed services"

    for service in "${services[@]}"; do
        echo "systemctl disable ${service}" | builder::on_chroot /build/rootfs
    done

}

disable::main "${@}"

################################################################################
#                                                                              #
################################################################################
