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

declare TARGET_RELEASE="${TARGET_RELEASE:-}"
declare APT_PROXY="${APT_PROXY:-}"

################################################################################
# Bootstrap the target directory                                               #
################################################################################

if [[ ! -d /build/rootfs ]]; then
    log::debug "Running debootstrap for ${TARGET_RELEASE}"

    if ! builder::bootstrap /build/rootfs; then
        exit::error "Bootstrap failed!"
    fi
fi

################################################################################
# EOL                                                                          #
################################################################################
