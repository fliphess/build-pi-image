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
declare TARGET_ADMIN_NAME="${TARGET_ADMIN_NAME:-}"
declare TARGET_ADMIN_PASS="${TARGET_ADMIN_PASS:-}"
declare TARGET_ADMIN_SSH_PUBKEY="${TARGET_ADMIN_SSH_PUBKEY:-}"

################################################################################
# Bail out if not configured                                                   #
################################################################################

if [[ -z "${TARGET_ADMIN_SSH_PUBKEY}" ]] ||
    [[ -z "${TARGET_ADMIN_NAME}" ]] ||
    [[ -z "${TARGET_ADMIN_PASS}" ]]; then
    log::warning "Not creating admin user: TARGET_ADMIN_PASS, TARGET_ADMIN_NAME or TARGET_ADMIN_SSH_PUBKEY not set!"
    exit 0
fi

################################################################################
#                                                                              #
################################################################################

function users::main() {
    ############################################################################
    # Create user account and set passwords                                    #
    ############################################################################

    log::debug "Create user account and set passwords"

    builder::on_chroot /build/rootfs <<-EOF
        if ! id -u ${TARGET_ADMIN_NAME} >/dev/null 2>&1; then
           adduser --disabled-password --gecos "" ${TARGET_ADMIN_NAME}
        fi

        if [ -n "${TARGET_ADMIN_PASS}" ]; then
           echo "${TARGET_ADMIN_NAME}:${TARGET_ADMIN_PASS}" | chpasswd
        fi
EOF

    ############################################################################
    # Configure sudo                                                           #
    ############################################################################

    log::debug "Setup and configure sudo for admin user account"

    if [[ -f /build/rootfs/etc/sudoers.d/010_pi-nopasswd ]]; then
        target::replace '^pi ' "${TARGET_ADMIN_NAME} " \
            /build/rootfs/etc/sudoers.d/010_pi-nopasswd
    else
        echo "${TARGET_ADMIN_NAME} ALL=(ALL) NOPASSWD: ALL" >>/build/rootfs/etc/sudoers.d/010_admin
    fi

    ############################################################################
    # Add admin user to groups                                                 #
    ############################################################################

    log::debug "Adding admin user to groups"

    builder::on_chroot /build/rootfs <<-EOF
        for GRP in input spi i2c gpio smbgroup pi; do
           groupadd -f -r "\$GRP"
        done

        for GRP in adm dialout cdrom audio users sudo video games plugdev input gpio spi i2c netdev render; do
          adduser ${TARGET_ADMIN_NAME} \${GRP}
        done
EOF

    ############################################################################
    # Setup SSH                                                                #
    ############################################################################

    log::debug "Setup SSH for main user"

    if [[ -n "${TARGET_ADMIN_SSH_PUBKEY}" ]]; then
        install -v -m 0700 -o 1000 -g 1000 -d "/build/rootfs/home/${TARGET_ADMIN_NAME}/.ssh"

        echo "${TARGET_ADMIN_SSH_PUBKEY}" >"/build/rootfs/home/${TARGET_ADMIN_NAME}/.ssh/authorized_keys"
        chown 1000:1000 "/build/rootfs/home/${TARGET_ADMIN_NAME}/.ssh/authorized_keys"

        chmod 0600 "/build/rootfs/home/${TARGET_ADMIN_NAME}/.ssh/authorized_keys"
    fi

}

users::main "${@}"

################################################################################
#                                                                              #
################################################################################
