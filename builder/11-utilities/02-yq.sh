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
# Install yq                                                                   #
################################################################################

function yq::main() {
    log::debug "Installing YQ utility"

    curl_args=(--fail --silent --show-error --location)

    YQ="$(
        curl \
            "${curl_args[@]}" \
            https://api.github.com/repos/mikefarah/yq/releases/latest |
            jq -r .tag_name
    )"

    curl "${curl_args[@]}" \
        --output /tmp/yq \
        "https://github.com/mikefarah/yq/releases/download/${YQ}/yq_linux_${TARGET_ARCH}"

    install -m 755 /tmp/yq /build/rootfs/usr/local/bin/yq

}

yq::main "${@}"

################################################################################
#                                                                              #
################################################################################
