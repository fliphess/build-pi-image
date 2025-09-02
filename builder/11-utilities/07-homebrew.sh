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

function homebrew::main() {

    ############################################################################
    # Install homebrew                                                         #
    ############################################################################

    log::debug "Installing homebrew linuxbrew"

    # Bypass check for root
    touch /build/rootfs/.dockerenv

    # Create src directory
    mkdir -p /build/rootfs/usr/src/homebrew

    # Download homebrew.sh installer
    curl_args=(--fail --silent --show-error --location)

    curl "${curl_args[@]}" \
        https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh \
        --output /build/homebrew.sh

    # Install homebrew.sh installer
    install -v -m 755 /build/homebrew.sh /build/rootfs/usr/src/homebrew/

    # Run homebrew installer
    builder::on_chroot /build/rootfs <<-EOF
        export PATH="/home/linuxbrew/.linuxbrew/bin:\${PATH}"
        yes | bash /usr/src/homebrew/homebrew.sh
EOF

    # Remove bypass
    rm /build/rootfs/.dockerenv
}

homebrew::main "${@}"

################################################################################
#                                                                              #
################################################################################
