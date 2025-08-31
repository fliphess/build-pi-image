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
declare TARGET_USER_NAME="${TARGET_USER_NAME:-}"
declare TARGET_USER_PASS="${TARGET_USER_PASS:-}"

function samba::main() {

    ############################################################################
    # SAMBA                                                                    #
    ############################################################################

    log::debug "Configuring Samba"

    # Copy config in place
    install -m 644 files/smb.conf /build/rootfs/etc/samba/smb.conf

    ############################################################################
    # Create groups and directories                                            #
    ############################################################################

    builder::on_chroot /build/rootfs <<-EOF
        # Add samba group
        groupadd smbgroup

        # If admin user is configured: Allow samba
        if [ -n "${TARGET_ADMIN_PASS}" ] && [ -n "${TARGET_ADMIN_NAME}" ]; then
            usermod -aG smbgroup ${TARGET_ADMIN_NAME}
        fi

        # Create samba directories
        mkdir -p /home/storage /home/shared /home/code
        chown -R root:smbgroup /home/storage /home/shared /home/code
        chmod -R 770 /home/storage /home/shared /home/code
EOF

}

samba::main "${@}"

################################################################################
#                                                                              #
################################################################################
