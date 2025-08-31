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

function system::main() {

    ############################################################################
    # Install /etc/fstab                                                       #
    ############################################################################

    log::debug "Installing /etc/fstab"

    install -v -m 644 files/fstab /build/rootfs/etc/fstab

    ############################################################################
    # Link /proc/mounts to /etc/mtab                                           #
    ############################################################################

    log::debug "Installing /etc/mtab"

    ln -nsf /proc/mounts /build/rootfs/etc/mtab

    ############################################################################
    # Setup zram swap                                                          #
    ############################################################################

    log::debug "Configure zram swap"

    install -v -m 644 files/zram.default \
        /build/rootfs/etc/default/zramswap

    ############################################################################
    # Setup zram logging                                                       #
    ############################################################################

    log::debug "Configure zram logs"

    install -v -m 644 files/log2ram.conf \
        /build/rootfs/etc/log2ram.conf

    ############################################################################
    # Expand /home filesystem at first boot                                    #
    ############################################################################

    log::debug "Installing /home resize script"

    install -v -m 644 files/growfs-home.service \
        /build/rootfs/etc/systemd/system/growfs-home.service

    ############################################################################
    # Install /etc/motd                                                        #
    ############################################################################

    log::debug "Installing /etc/motd"

    install -v -m 644 files/motd /build/rootfs/etc/

    ############################################################################
    # Installing sysctl config                                                 #
    ############################################################################

    log::debug "Installing sysctl config"

    install -v -m 644 files/sysctl.conf \
        /build/rootfs/etc/sysctl.d/50-raspi.conf

    ############################################################################
    # Udev                                                                     #
    ############################################################################

    if [[ "${*}" =~ --qemu ]]; then
        log::debug "Setup udev for qemu"

        install -m 644 files/90-qemu.rules \
            /build/rootfs/etc/udev/rules.d/
    fi

    ############################################################################
    # Lock root account                                                        #
    ############################################################################

    log::debug "Lock the root account and make passwordless"

    builder::on_chroot /build/rootfs <<-EOF
        usermod --pass='*' root
EOF

    ############################################################################
    # Create groups                                                            #
    ############################################################################

    log::debug "Creating group"

    builder::on_chroot /build/rootfs <<-EOF
        for group in input spi i2c gpio; do
            groupadd -f -r "\$group"
        done
EOF

    ############################################################################
    # Disable forward to syslog                                                #
    ############################################################################

    log::debug "Configure journald"

    mkdir -p /build/rootfs/etc/systemd/journald.conf.d

    cat >/build/rootfs/etc/systemd/journald.conf.d/099-piconfig.conf <<-EOF
[Journal]
ForwardToSyslog=no
SystemKeepFree=25M
SystemMaxUse=20M
EOF

    ############################################################################
    # Configure avahi                                                          #
    ############################################################################

    log::debug "Configuring avahi daemon"

    if [[ -e "/build/rootfs/etc/avahi/avahi-daemon.conf" ]]; then
        log::debug "Configure avahi daemon"

        sed -i 's/^#\?publish-workstation=.*/publish-workstation=yes/' /build/rootfs/etc/avahi/avahi-daemon.conf
    fi

    ############################################################################
    # Fix bluetooth permissions                                                #
    ############################################################################

    log::debug "Fixing bluetooth configuration directory file permissions"

    mkdir -p /build/rootfs/etc/systemd/system/bluetooth.service.d

    cat >/build/rootfs/etc/systemd/system/bluetooth.service.d/override.conf <<-EOF
[Service]
ConfigurationDirectoryMode=0755
EOF

    ############################################################################
    # Fix "blkmapd:                                                            #
    # open pipe file /run/rpc_pipefs/nfs/blocklayout failed:                   #
    # No such file or directory"                                               #
    ############################################################################

    log::debug "Fixing blkmap service"

    mkdir -p /build/rootfs/etc/systemd/system/nfs-blkmap.service.d

    cat >/build/rootfs/etc/systemd/system/nfs-blkmap.service.d/fixpipe.conf <<-EOF
[Service]
ExecStartPre=/usr/sbin/modprobe blocklayoutdriver
EOF

    ############################################################################
    # Purge locales                                                            #
    ############################################################################

    log::debug "Purging locales"

    builder::on_chroot /build/rootfs <<-EOF
        dpkg-reconfigure localepurge
        localepurge
EOF

    ############################################################################
    # Fix error in udev alsa                                                   #
    ############################################################################

    log::debug "Fixing alsa udev rules"

    install -m 644 files/90-alsa-restore.rules /build/rootfs/etc/udev/rules.d/

}

system::main "${@}"

################################################################################
#                                                                              #
################################################################################
