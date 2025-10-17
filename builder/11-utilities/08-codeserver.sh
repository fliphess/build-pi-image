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

curl_args=(
    --fail
    --silent
    --show-error
    --location
)

function codeserver::main() {
    ############################################################################
    # Installing code-server                                                   #
    ############################################################################

    log::debug "Installing code-server"

    mkdir -p /build/rootfs/usr/src/code-server

    ############################################################################
    # Get latest version                                                       #
    ############################################################################

    cs_version="$(
        curl \
            "${curl_args[@]}" \
            https://api.github.com/repos/coder/code-server/releases/latest |
            jq -r .tag_name
    )"

    curl "${curl_args[@]}" \
        "https://github.com/coder/code-server/releases/download/${cs_version}/code-server_${cs_version//v/}_${TARGET_ARCH}.deb" \
        --output "/build/rootfs/usr/src/code-server/code-server-${cs_version}.deb"

    ############################################################################
    # Install                                                                  #
    ############################################################################

    builder::on_chroot /build/rootfs <<-EOF
        dpkg -i "/usr/src/code-server/code-server-${cs_version}.deb"
EOF

}

codeserver::main "${@}"

################################################################################
#                                                                              #
################################################################################
