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

#declare TARGET_USER_NAME="${TARGET_USER_NAME:-}"
#declare TARGET_USER_SSH_PUBKEY="${TARGET_USER_SSH_PUBKEY:-}"

#
# Setup SSH
#

#log::debug "Setup SSH for main user"
#
#if [[ -n "${TARGET_USER_SSH_PUBKEY}" ]]; then
#    install -v -m 0700 -o 1000 -g 1000 -d "/build/rootfs/home/${TARGET_USER_NAME}/.ssh"
#
#    echo "${TARGET_USER_SSH_PUBKEY}" >"/build/rootfs/home/${TARGET_USER_NAME}/.ssh/authorized_keys"
#
#    chown 1000:1000 "/build/rootfs/home/${TARGET_USER_NAME}/.ssh/authorized_keys"
#
#    chmod 0600 "/build/rootfs/home/${TARGET_USER_NAME}/.ssh/authorized_keys"
#fi

#
# Disable password auth for SSH
#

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
