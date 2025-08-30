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
# Add a timestamp to the image                                                 #
################################################################################

function start::main() {
    log::debug "Creating timestamp"

    date +%Y-%m-%d-%H%M%S >/build/build-time
    install -m 644 /build/build-time /build/rootfs/etc/build-time
}

start::main "${@}"

################################################################################
#                                                                              #
################################################################################
