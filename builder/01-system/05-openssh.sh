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
#                                                                              #
################################################################################

function ssh::main() {
    ############################################################################
    # Remove small Diffie-Hellman moduli                                       #
    ############################################################################

    log::debug "Removing too small diffie-hellman ciphers from moduli file"

    awk '$5 >= 3071' /build/rootfs/etc/ssh/moduli >/build/rootfs/etc/ssh/moduli.safe
    mv /build/rootfs/etc/ssh/moduli.safe /build/rootfs/etc/ssh/moduli

    ############################################################################
    # Only use secure cyphers                                                  #
    ############################################################################

    log::debug "Restricting OpenSSH to secure ciphers only"

    echo -e "# Restrict key exchange, cipher, and MAC algorithms, as per sshaudit.com\n# hardening guide.\n KexAlgorithms sntrup761x25519-sha512,sntrup761x25519-sha512@openssh.com,curve25519-sha256,curve25519-sha256@libssh.org,gss-curve25519-sha256-,diffie-hellman-group16-sha512,gss-group16-sha512-,diffie-hellman-group18-sha512,diffie-hellman-group-exchange-sha256\n\nCiphers chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes256-ctr,aes192-ctr,aes128-gcm@openssh.com,aes128-ctr\n\nMACs hmac-sha2-256-etm@openssh.com,hmac-sha2-512-etm@openssh.com,umac-128-etm@openssh.com\n\nHostKeyAlgorithms sk-ssh-ed25519-cert-v01@openssh.com,ssh-ed25519-cert-v01@openssh.com,rsa-sha2-512-cert-v01@openssh.com,rsa-sha2-256-cert-v01@openssh.com,sk-ssh-ed25519@openssh.com,ssh-ed25519,rsa-sha2-512,rsa-sha2-256\n\nRequiredRSASize 3072\n\nCASignatureAlgorithms sk-ssh-ed25519@openssh.com,ssh-ed25519,rsa-sha2-512,rsa-sha2-256\n\nGSSAPIKexAlgorithms gss-curve25519-sha256-,gss-group16-sha512-\n\nHostbasedAcceptedAlgorithms sk-ssh-ed25519-cert-v01@openssh.com,ssh-ed25519-cert-v01@openssh.com,sk-ssh-ed25519@openssh.com,ssh-ed25519,rsa-sha2-512-cert-v01@openssh.com,rsa-sha2-512,rsa-sha2-256-cert-v01@openssh.com,rsa-sha2-256\n\nPubkeyAcceptedAlgorithms sk-ssh-ed25519-cert-v01@openssh.com,ssh-ed25519-cert-v01@openssh.com,sk-ssh-ed25519@openssh.com,ssh-ed25519,rsa-sha2-512-cert-v01@openssh.com,rsa-sha2-512,rsa-sha2-256-cert-v01@openssh.com,rsa-sha2-256\n\n" >/build/rootfs/etc/ssh/sshd_config.d/hardening.conf

    ############################################################################
    # Use our own preferred config                                             #
    ############################################################################

    log::debug "Create raspi SSH config file"

    cat >/build/rootfs/etc/ssh/sshd_config.d/99raspi.conf <<EOF
Port 22
AddressFamily any
ListenAddress 0.0.0.0
UsePAM no

PasswordAuthentication no
ChallengeResponseAuthentication no
HostbasedAuthentication no
KbdInteractiveAuthentication no

IgnoreUserKnownHosts yes
PubkeyAuthentication yes

PermitRootLogin prohibit-password
PermitEmptyPasswords no

SyslogFacility AUTH
LogLevel INFO

LoginGraceTime 2m
StrictModes yes
MaxAuthTries 2
MaxSessions 10

HostKey /etc/ssh/ssh_host_ed25519_key
HostKey /etc/ssh/ssh_host_rsa_key
EOF

    ############################################################################
    # Enable services                                                          #
    ############################################################################

    log::debug "Enable SSH at boot"

    builder::on_chroot /build/rootfs <<-EOF
        systemctl enable ssh.service
        systemctl enable sshd-keygen.service

        systemctl disable regenerate_ssh_host_keys.service
        systemctl mask regenerate_ssh_host_keys.service
EOF

    ############################################################################
    # Remove pi from sudoers                                                   #
    ############################################################################

    log::debug "Remove pi from sudoers"

    if [[ -f /etc/sudoers.d/010_pi-nopasswd ]]; then
        sed -e '/^pi/ s/^#*/#/' -i /etc/sudoers.d/010_pi-nopasswd
    fi

}

ssh::main "${@}"

################################################################################
#                                                                              #
################################################################################
