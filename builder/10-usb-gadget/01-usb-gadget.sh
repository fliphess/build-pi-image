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
# Don't enable usb-gadget when on QEMU                                         #
################################################################################

if [[ "${*}" =~ --qemu ]]; then
    log::info "Not setting up usb-gadget on QEMU!"
    exit 0
fi

################################################################################
#                                                                              #
################################################################################

function usbgadget::main() {
    ############################################################################
    # Install usb gadget script and unit files                                 #
    ############################################################################

    log::debug "Setup usb-gadget service"

    install -m 755 files/usb-gadget.sh \
        /build/rootfs/usr/local/bin/usb-gadget.sh

    install -m 644 files/usb-gadget.service \
        /build/rootfs/lib/systemd/system/usb-gadget.service

    ############################################################################
    # Configure network manager                                                #
    ############################################################################

    log::debug "Configure network manager for usb gadget"

    declare nmdir=/build/rootfs/etc/NetworkManager/system-connections

    install -m 600 files/nm/bridge-slave-usb1.nmconnection \
        "${nmdir}/bridge-slave-usb1.nmconnection"

    install -m 600 files/nm/bridge-slave-usb0.nmconnection \
        "${nmdir}/bridge-slave-usb0.nmconnection"

    install -m 600 files/nm/bridge-br0.nmconnection \
        "${nmdir}/bridge-br0.nmconnection"

    ############################################################################
    # Configure dnsmasq                                                        #
    ############################################################################

    log::debug "Configure dnsmasq for usb-gadget"

    install -m 644 files/dnsmasq/br0 /build/rootfs/etc/dnsmasq.d/br0
    install -m 644 files/dnsmasq/default /build/rootfs/etc/default/dnsmasq

    ############################################################################
    # Chgange startup dependencies for dnsmasq                                 #
    ############################################################################

    log::debug "Changing startup dependencies for dnsmasq"

    target::replace "Requires=network-online.target" "Requires=network-online.target sys-subsystem-net-devices-usb0.device sys-subsystem-net-devices-usb1.device" \
        /build/rootfs/lib/systemd/system/dnsmasq.service

    target::replace 'Type=forking' "Type=forking\nRestart=on-failure\nRestartSec=3" \
        /build/rootfs/lib/systemd/system/dnsmasq.service

    ############################################################################
    # Add libcomposite                                                         #
    ############################################################################

    log::debug "Configure libcomposite and dwc2"

    {
        echo libcomposite
        echo dwc2
    } >>/build/rootfs/etc/modules

    ############################################################################
    # Enable services                                                          #
    ############################################################################

    log::debug "Run usb-gadget.service at boot time"

    builder::on_chroot /build/rootfs <<EOF
    systemctl enable usb-gadget.service
EOF

}

usbgadget::main "${@}"

################################################################################
#                                                                              #
################################################################################
