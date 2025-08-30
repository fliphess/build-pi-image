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

function tailscale::main() {
    ############################################################################
    # Set forwarding for tailscale (exit node, subnet routes etc)              #
    ############################################################################

    log::debug "Setup sysctl settings for tailscale"

    cat >/build/rootfs/etc/sysctl.d/90-tailscale.conf <<-EOF
net.ipv4.ip_forward = 1
net.ipv6.conf.all.forwarding = 1
EOF

}

tailscale::main "${@}"

################################################################################
#                                                                              #
################################################################################
