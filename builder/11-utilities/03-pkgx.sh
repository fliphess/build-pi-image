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
declare TARGET_ARCH="${TARGET_ARCH:-arm64}"

################################################################################
# Install pkgx                                                                   #
################################################################################

function pkgx::main() {
    log::debug "Installing PKGX utility"

    curl_args=(
        --fail
        --silent
        --show-error
        --location
    )

    curl "${curl_args[@]}" https://pkgx.sh --output /tmp/pkgx.sh
    install -m 755 /tmp/pkgx.sh /build/rootfs/tmp/pkgx.sh

    builder::on_chroot /build/rootfs <<-EOF
    bash /tmp/pkgx.sh && rm /tmp/pkgx.sh
EOF

}

pkgx::main "${@}"

################################################################################
#                                                                              #
################################################################################
