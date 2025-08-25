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
# Install /etc/fstab                                                           #
################################################################################

log::debug "Installing /etc/fstab"
install -v -m 644 files/fstab /build/rootfs/etc/fstab

################################################################################
# Link /proc/mounts to /etc/mtab                                               #
################################################################################

log::debug "Installing /etc/mtab"
ln -nsf /proc/mounts /build/rootfs/etc/mtab

################################################################################
# Install /etc/motd                                                            #
################################################################################

log::debug "Installing /etc/motd"
install -v -m 644 files/motd /build/rootfs/etc/

################################################################################
# Installing sysctl config                                                     #
################################################################################

log::debug "Installing sysctl config"
install -v -m 644 files/sysctl.conf /build/rootfs/etc/sysctl.d/50-raspi.conf

################################################################################
# Move homedirs to /data                                                       #
################################################################################

log::debug "Move homedirs to /data"

install -v -m 711 -d /build/rootfs/data/home

if compgen -G "/build/rootfs/home/*" > /dev/null; then
    mv -f /build/rootfs/home/* /build/rootfs/data/home/
fi

ln -sf /data/home /home

install -v -m 644 files/home.mount \
    /build/rootfs/etc/systemd/system/home.mount

install -v -m 644 files/home.automount \
    /build/rootfs/etc/systemd/system/home.automount

builder::on_chroot /build/rootfs <<-EOF
    systemctl enable home.mount
    systemctl enable home.automount
EOF

################################################################################
# Setup zram                                                                   #
################################################################################

if [[ "${ENABLE_ZRAM:-0}" == "1" ]]; then
    log::debug "Configuring zRam"

    install -v -m 644 files/zram.default /build/rootfs/etc/default/zramswap

    builder::on_chroot /build/rootfs <<-EOF
    systemctl enable zramswap.service
EOF
else
    log::debug "Disabling zramswap"

    builder::on_chroot /build/rootfs <<-EOF
    systemctl disable zramswap.service
    systemctl mask zramswap.service
EOF

fi

################################################################################
# Udev                                                                         #
################################################################################

if [[ "${*}" =~ --qemu ]]; then
    log::debug "Setup udev for qemu"

    install -m 644 files/90-qemu.rules /build/rootfs/etc/udev/rules.d/
fi

################################################################################
# Lock root account                                                            #
################################################################################

log::debug "Lock the root account and make passwordless"

builder::on_chroot /build/rootfs <<EOF
usermod --pass='*' root
EOF

################################################################################
# Disable forward to syslog                                                    #
################################################################################

log::debug "Disable forward logging from journald to syslog"

mkdir -p /build/rootfs/etc/systemd/journald.conf.d

cat >/build/rootfs/etc/systemd/journald.conf.d/030-no-syslog.conf <<EOF
[Journal]
ForwardToSyslog=no
EOF

################################################################################
# Configure avahi                                                              #
################################################################################

log::debug "Configuring avahi daemon"

if [[ -e "/build/rootfs/etc/avahi/avahi-daemon.conf" ]]; then
    log::debug "Configure avahi daemon"

    sed -i 's/^#\?publish-workstation=.*/publish-workstation=yes/' /build/rootfs/etc/avahi/avahi-daemon.conf
fi

################################################################################
# Fix bluetooth permissions                                                    #
################################################################################

log::debug "Fixing bluetooth configuration directory file permissions"

mkdir -p /build/rootfs/etc/systemd/system/bluetooth.service.d

cat >/build/rootfs/etc/systemd/system/bluetooth.service.d/override.conf <<EOF
[Service]
ConfigurationDirectoryMode=0755
EOF

################################################################################
# Fix "blkmapd:                                                                #
# open pipe file /run/rpc_pipefs/nfs/blocklayout failed:                       #
# No such file or directory"                                                   #
################################################################################

log::debug "Fixing blkmap service"

mkdir -p /build/rootfs/etc/systemd/system/nfs-blkmap.service.d

cat >/build/rootfs/etc/systemd/system/nfs-blkmap.service.d/fixpipe.conf <<EOF
[Service]
ExecStartPre=/usr/sbin/modprobe blocklayoutdriver
EOF

################################################################################
# Fix error in udev alsa                                                       #
################################################################################

log::debug "Fixing alsa udev rules"

install -m 644 files/90-alsa-restore.rules /build/rootfs/etc/udev/rules.d/

################################################################################
# Disable services                                                             #
################################################################################

log::debug "Disable unused common services"

builder::on_chroot /build/rootfs <<EOF
systemctl mask rsyslog.service
systemctl mask tmp.mount
EOF

################################################################################
#                                                                              #
################################################################################
