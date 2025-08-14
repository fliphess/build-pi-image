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

log::debug "Disable password auth for SSH"

sed -i -Ee 's/^#?[[:blank:]]*PubkeyAuthentication[[:blank:]]*no[[:blank:]]*$/PubkeyAuthentication yes/
s/^#?[[:blank:]]*PasswordAuthentication[[:blank:]]*yes[[:blank:]]*$/PasswordAuthentication no/' "/build/rootfs"/etc/ssh/sshd_config

#
# Enable services
#

log::debug "Enable SSH at boot"

builder::on_chroot /build/rootfs <<EOF
systemctl enable ssh
systemctl enable regenerate_ssh_host_keys
EOF

#
# Remove SSH host keys
#

log::debug "Remove SSH host keys"
rm -f /build/rootfs/etc/ssh/ssh_host_*_key*
