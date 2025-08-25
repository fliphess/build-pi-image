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
# Update to the latest version, clean, autoremove and purge
################################################################################

log::debug "Running cleanup and last package updates"

builder::on_chroot /build/rootfs <<EOF
apt-get --yes update --allow-releaseinfo-change
apt-get --yes dist-upgrade --no-install-recommends --auto-remove --purge
apt-get --yes autoremove
apt-get --yes clean
EOF

################################################################################
#                                                                              #
################################################################################
