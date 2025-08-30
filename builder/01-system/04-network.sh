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

function network::main() {

    ############################################################################
    # Configure DNS resolving                                                  #
    ############################################################################

    log::debug "Configure DNS resolving"

    install -m 644 files/resolv.conf /build/rootfs/etc/

    ############################################################################
    # Set hostname                                                             #
    ############################################################################

    log::debug "Set the hostname for the pi"

    echo "${TARGET_HOSTNAME:-raspberry-pi}" >/build/rootfs/etc/hostname

    echo "127.0.1.1     ${TARGET_HOSTNAME:-raspberry-pi}" >>/build/rootfs/etc/hosts

    ############################################################################
    # Enable predictable network interface names                               #
    ############################################################################

    log::debug "Enable predictable network interface names and network manager"

    builder::on_chroot /build/rootfs <<-EOF
        raspi-config nonint do_net_names 1
EOF

    ############################################################################
    # rfkill unblock service                                                   #
    ############################################################################

    log::debug "Setting up rfkill-unblock.service"
    install -m 644 files/rfkill-unblock.service /build/rootfs/etc/systemd/system/

    ############################################################################
    # Unblock bluetooth rfkill, don't wait for network                         #
    ############################################################################

    log::debug "Reconfigure rfkill settings for bluetooth"

    mkdir -p /build/rootfs/var/lib/systemd/rfkill/

    ############################################################################
    # Whitelist bluetooth devices at boot                                      #
    ############################################################################

    # Newer versions of raspberrypi-sys-mods set rfkill.default_state=0 to prevent
    # radiating on 5GHz bands until the WLAN regulatory domain is set.
    # Unfortunately, this also blocks bluetooth, so we whitelist the known
    # on-board BT adapters here.

    #           5                 miniuart 4      miniuart Zero   miniuart other  other
    for addr in 107d50c000.serial 3f215040.serial 20215040.serial fe215040.serial soc; do
        echo 0 >"/build/rootfs/var/lib/systemd/rfkill/platform-${addr}:bluetooth"
    done

    ############################################################################
    # Mask and disable networkd and other network services                     #
    ############################################################################

    log::debug "Disable unused or conflicting network services"

    declare -a disabled=(
        dhcpcd.service
        systemd-resolved.service
        systemd-networkd.service
        systemd-networkd.socket
        systemd-networkd-wait-online.service
        systemd-networkd-wait-online@.service
        NetworkManager-wait-online.service
    )

    for service in "${disabled[@]}"; do
        builder::on_chroot /build/rootfs <<-EOF
            systemctl is-enabled --quiet ${service} && systemctl disable --no-reload ${service}
            systemctl mask ${service}
EOF
    done

    ############################################################################
    # Configure NetworkManager                                                 #
    ############################################################################

    log::debug "Configure networkmanager"

    cat >/build/rootfs/var/lib/NetworkManager/NetworkManager.state <<-EOF
[main]
NetworkingEnabled=true
WirelessEnabled=true
WirelessHardwareEnabled=true
EOF

    ############################################################################
    # Enable network services                                                  #
    ############################################################################

    log::debug "Enable network services at boot time"

    builder::on_chroot /build/rootfs <<-EOF
        systemctl enable NetworkManager.service
        systemctl enable rfkill-unblock.service
EOF

    ############################################################################
    # Disable wifi-check.sh                                                    #
    ############################################################################

    log::debug "Disable wifi-check in bash profile"

    builder::on_chroot /build/rootfs <<-EOF
        if [ -e /etc/profile.d/wifi-check.sh ] ; then
            mv /etc/profile.d/wifi-check.sh /etc/profile.d/wifi-check.sh.bak
        fi
EOF
}

network::main "${@}"

################################################################################
#                                                                              #
################################################################################
