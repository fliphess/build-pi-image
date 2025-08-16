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

# We have a chicken and egg problem here: We want to install the
# raspberrypi-archive-keyring package with the gpg key
# from archive.raspberrypi.org, but we need a GPG key for that.
#
# So we download the key, use it to install the package,
# remove our temporary key and keep reusing the final one from the package...
# It's inconvenient but so be it...
#

#
# Setup apt sources
#

log::debug "Setup apt sources"

install -m 644 files/debian.sources /build/rootfs/etc/apt/sources.list.d/
install -m 644 files/raspi.sources /build/rootfs/etc/apt/sources.list.d/

#
# In debian the default sources list is gone, so lets remove it if found
#
if [[ -f /build/rootfs/etc/apt/sources.list ]]; then
    rm /build/rootfs/etc/apt/sources.list
fi

#
# Replace the placeholders in apt sources files
#
log::debug "Replace placeholders in apt source files"

target::replace "RELEASE" "${TARGET_RELEASE}" /build/rootfs/etc/apt/sources.list.d/debian.sources
target::replace "RELEASE" "${TARGET_RELEASE}" /build/rootfs/etc/apt/sources.list.d/raspi.sources

#
# Configure raspi apt sources
#
log::debug "Setup raspberry specific source repositories"
install -m 644 files/50raspi /build/rootfs/etc/apt/apt.conf.d/

#
# Configure apt proxy if set in env vars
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
# Configure GPG key
#
curl_args=(--fail --silent --show-error --location)

curl "${curl_args[@]}" \
    --output /tmp/raspberrypi.gpg \
    "https://archive.raspberrypi.com/debian/raspberrypi.gpg.key"

log::debug "Configure GPG key for raspberry pi source repositories"

gpg --dearmor </tmp/raspberrypi.gpg >/build/raspberrypi.gpg
install -m 644 /build/raspberrypi.gpg /build/rootfs/etc/apt/keyrings/raspberrypi.pgp

#
# Add the other architecture
#
log::debug "Set architecture settings for apt and install keyring"

builder::on_chroot /build/rootfs <<-\EOF
ARCH="$(dpkg --print-architecture)"

if [ "$ARCH" = "armhf" ]; then
	dpkg --add-architecture arm64
elif [ "$ARCH" = "arm64" ]; then
	dpkg --add-architecture armhf
fi

apt-get --yes update
apt-get --yes install raspberrypi-archive-keyring
apt-get dist-upgrade --yes
EOF

#
# Replace our temporary source with the longterm one
#
target::replace \
    "/etc/apt/keyrings/raspberrypi.pgp" \
    "/usr/share/keyrings/raspberrypi-archive-keyring.gpg" \
    /build/rootfs/etc/apt/sources.list.d/raspi.sources

#
# Remove leftover keyring
#
if [[ -f /build/rootfs/etc/apt/keyrings/raspberrypi.pgp ]]; then
    rm /build/rootfs/etc/apt/keyrings/raspberrypi.pgp
fi
