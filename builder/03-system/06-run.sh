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

#
# Placeholder variables
#

declare TARGET_USER_NAME="${TARGET_USER_NAME:-}"
declare TARGET_USER_PASS="${TARGET_USER_PASS:-}"
declare TARGET_USER_SSH_PUBKEY="${TARGET_USER_SSH_PUBKEY:-}"

#
# Create user account and set passwords
#

log::debug "Create user account and set passwords"

builder::on_chroot /build/rootfs <<EOF
if ! id -u ${TARGET_USER_NAME} >/dev/null 2>&1; then
	adduser --disabled-password --gecos "" ${TARGET_USER_NAME}
fi

if [ -n "${TARGET_USER_PASS}" ]; then
	echo "${TARGET_USER_NAME}:${TARGET_USER_PASS}" | chpasswd
fi
echo "root:root" | chpasswd
EOF

#
# Create and configure groups for user
#

log::debug "Create and configure groups for user"

builder::on_chroot /build/rootfs <<EOF
for GRP in input spi i2c gpio; do
	groupadd -f -r "\$GRP"
done

for GRP in adm dialout cdrom audio users sudo video games plugdev input gpio spi i2c netdev render; do
  adduser ${TARGET_USER_NAME} \${GRP}
done
EOF

#
# Configure sudo
#

log::debug "Setup and configure sudo for main user account"

if [[ -f /build/rootfs/etc/sudoers.d/010_pi-nopasswd ]]; then
    target::replace '^pi ' "${TARGET_USER_NAME} " /build/rootfs/etc/sudoers.d/010_pi-nopasswd
fi

#
# Lock root account
#

log::debug "Lock the root account and make passwordless"

builder::on_chroot /build/rootfs <<EOF
usermod --pass='*' root
EOF
