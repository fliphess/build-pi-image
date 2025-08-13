#!/usr/bin/env bash
set -e -u -o pipefail

# Enable debug mode when given
if [[ "${*}" =~ --debug ]]; then
    set -x
fi

# shellcheck source=/dev/null
source library.sh || exit 1

declare TARGET_TEMP_REPO="${TARGET_TEMP_REPO:-}"
declare TARGET_RELEASE="${TARGET_RELEASE:-}"
declare APT_PROXY="${APT_PROXY:-}"

#
# Bootstrap the target directory
#
if [[ ! -d /build/rootfs ]]; then
    log::debug "Running debootstrap for ${TARGET_RELEASE}"

    if ! builder::bootstrap /build/rootfs; then
        exit::error "Bootstrap failed!"
    fi
fi

#
# Setup apt sources
#

log::debug "Setup apt sources"

install -m 644 files/sources.list /build/rootfs/etc/apt/
install -m 644 files/raspi.list /build/rootfs/etc/apt/sources.list.d/

#
# Replace the placeholders in apt sources files
#

log::debug "Replace placeholders in apt source files"

target::replace "RELEASE" "${TARGET_RELEASE}" /build/rootfs/etc/apt/sources.list
target::replace "RELEASE" "${TARGET_RELEASE}" /build/rootfs/etc/apt/sources.list.d/raspi.list

#
# Configure apt proxy
#
if [[ -n "${APT_PROXY}" ]]; then
    log::debug "Configuring apt proxy"

    install -m 644 files/51cache /build/rootfs/etc/apt/apt.conf.d/51cache
    target::replace "APT_PROXY" "${APT_PROXY}" /build/rootfs/etc/apt/apt.conf.d/51cache
else
    log::debug "Not configuring apt proxy"

    rm -f /build/rootfs/etc/apt/apt.conf.d/51cache
fi

#
# Configure temporary repositories
#

if [[ -n "${TARGET_TEMP_REPO}" ]]; then
    log::debug "Installing temporary apt repositories"

    install -m 644 /dev/null /build/rootfs/etc/apt/sources.list.d/00-temp.list
    echo "${TARGET_TEMP_REPO//RELEASE/${TARGET_RELEASE}}" >/build/rootfs/etc/apt/sources.list.d/00-temp.list
else
    log::debug "Not installing temporary apt repositories"

    rm -f /build/rootfs/etc/apt/sources.list.d/00-temp.list
fi

#
# Configure GPG key
#

log::debug "Configure GPG key for raspberry pi source repositories"

gpg --dearmor </etc/raspberrypi.gpg >/build/raspberrypi.gpg
install -m 644 /build/raspberrypi.gpg /build/rootfs/etc/apt/trusted.gpg.d/

#
# Add the other architecture
#
log::debug "Set architecture settings for apt"

builder::on_chroot /build/rootfs <<-\EOF
ARCH="$(dpkg --print-architecture)"

if [ "$ARCH" = "armhf" ]; then
	dpkg --add-architecture arm64
elif [ "$ARCH" = "arm64" ]; then
	dpkg --add-architecture armhf
fi

apt modernize-sources
rm /etc/apt/sources.list.d/*.bak

apt-get -y update --audit
apt-get dist-upgrade -y
EOF
