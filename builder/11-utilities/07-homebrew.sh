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
# Install homebrew                                                             #
################################################################################

log::debug "Installing homebrew linuxbrew"

mkdir -p /build/rootfs/usr/src/homebrew

curl_args=(--fail --silent --show-error --location)

curl "${curl_args[@]}" \
    https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh \
    --output /build/homebrew.sh

install -v -m 755 /build/homebrew.sh /rootfs/usr/src/homebrew/homebrew.sh

builder::on_chroot /build/rootfs <<-EOF
    export PATH="/home/linuxbrew/.linuxbrew/bin:\${PATH}"
    yes | bash /usr/src/homebrew/homebrew.sh
EOF

################################################################################
#                                                                              #
################################################################################
