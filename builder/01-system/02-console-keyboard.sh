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

function console::main() {

    ############################################################################
    # Do console setup                                                         #
    ############################################################################

    log::debug "Setup console configuration"

    sed -i 's/^FONTFACE=.*/FONTFACE=""/;s/^FONTSIZE=.*/FONTSIZE=""/' \
        /build/rootfs/etc/default/console-setup

    ############################################################################
    # Console settings                                                         #
    ############################################################################

    log::debug "Setup font and keyboard settings for console"

    builder::on_chroot /build/rootfs <<-EOF
        setupcon --force --save-only -v
EOF

    ############################################################################
    # Configure keyboard                                                       #
    ############################################################################

    log::debug "Setup default settings for keyboard"

    target::replace "PLACEHOLDER" "" /build/rootfs/etc/default/keyboard

    log::debug "Execute keyboard configuration"

    builder::on_chroot /build/rootfs <<-EOF
        DEBIAN_FRONTEND=noninteractive
        dpkg-reconfigure keyboard-configuration console-setup
EOF

}

console::main "${@}"

################################################################################
#                                                                              #
################################################################################
