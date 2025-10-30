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

    install -m 711 -d /build/rootfs/etc/devbox

    {
        echo "BASE_OS=\"trixie\""
        echo "BUILD_ARCH=\"$(uname -n)\""
        echo "BUILD_NODE=\"$(uname -n)\""
        echo "BUILD_NOTE=\"Generated using pi-builder\""
        echo "BUILD_OS=\"$(uname -s)\""
        echo "BUILD_RELEASE=\"${TARGET_RELEASE:-}\""
        echo "BUILD_REPO=\"${TARGET_DIST_REPO:-}\""
        echo "BUILD_TIME=\"$(date)\""
        echo "BUILD_USER=\"$(whoami)\""
        echo "TARGET_DIST_NAME=\"${TARGET_DIST_NAME:-}\""
        echo "TARGET_GIT_HASH=\"${TARGET_GIT_HASH:-}\""
        echo "TARGET_HOSTNAME=\"${TARGET_HOSTNAME:-}\""
        echo "TARGET_TIMEZONE=\"${TARGET_TIMEZONE:-}\""

    } >>/build/build-variables

    date +%Y-%m-%d-%H%M%S >/build/build-time

    install -m 644 /build/build-time /build/rootfs/etc/devbox/build-time
    install -m 644 /build/build-variables /build/rootfs/etc/devbox/build-variables

}

start::main "${@}"

################################################################################
#                                                                              #
################################################################################
