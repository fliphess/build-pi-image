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
declare TARGET_HOSTNAME="${TARGET_HOSTeNAME:-raspberry-pi}"
declare WPA_COUNTRY="${WPA_COUNTRY:-}"

#
# Set WIFI Country configuration
#
log::debug "Set wifi Country configuration"

if [[ -n "${WPA_COUNTRY}" ]]; then
    builder::on_chroot /build/rootfs <<-EOF
SUDO_USER="${TARGET_USER_NAME}" raspi-config nonint do_wifi_country "${WPA_COUNTRY}"
EOF
fi

#
# Unblock rfkill, don't wait for network
#
log::debug "Reconfigure rfkill settings for bluetooth"

mkdir -p /build/rootfs/var/lib/systemd/rfkill/

# Newer versions of raspberrypi-sys-mods set rfkill.default_state=0 to prevent
# radiating on 5GHz bands until the WLAN regulatory domain is set.
# Unfortunately, this also blocks bluetooth, so we whitelist the known
# on-board BT adapters here.
#           5                 miniuart 4      miniuart Zero   miniuart other  other
for addr in 107d50c000.serial 3f215040.serial 20215040.serial fe215040.serial soc; do
    echo 0 >"/build/rootfs/var/lib/systemd/rfkill/platform-${addr}:bluetooth"
done

#
# Mask and disable networkd and other network services
#
log::debug "Disable unused or conflicting network services"

declare -a disabled=(
    dhcpcd
    systemd-resolved
    systemd-networkd.service
    systemd-networkd.socket
    systemd-networkd-wait-online.service
    systemd-networkd-wait-online@.service
    NetworkManager-wait-online.service
)

for service in "${disabled[@]}"; do
    builder::on_chroot /build/rootfs <<-EOF
systemctl disable ${service}
systemctl mask ${service}
EOF
done

log::debug "Configure networkmanager"

cat >/build/rootfs/var/lib/NetworkManager/NetworkManager.state <<EOF
[main]
NetworkingEnabled=true
WirelessEnabled=true
WirelessHardwareEnabled=true
EOF

#
# rfkill unblock
#
log::debug "Setting up rfkill-unblock.service"
install -m 644 files/rfkill-unblock.service /build/rootfs/etc/systemd/system/

#
# Configure DNS resolving
#
log::debug "Configure DNS resolving"
install -m 644 files/resolv.conf /build/rootfs/etc/

#
# Set hostname
#
log::debug "Set the hostname for the pi"
echo "${TARGET_HOSTNAME}" >/build/rootfs/etc/hostname
echo "127.0.1.1     ${TARGET_HOSTNAME}" >>/build/rootfs/etc/hosts

#
# Enable predictable network interface names
#
log::debug "Enable predictable network interface names and network manager"
builder::on_chroot /build/rootfs <<EOF
SUDO_USER="${TARGET_USER_NAME}" raspi-config nonint do_net_names 1
EOF

#
# Enable network services
#
builder::on_chroot /build/rootfs <<-EOF
systemctl enable NetworkManager.service
systemctl enable rfkill-unblock.service
EOF
