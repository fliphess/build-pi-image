#!/usr/bin/env bash
################################################################################
# We have a chicken and egg problem here: We want to install the               #
# raspberrypi-archive-keyring package with the gpg key                         #
# from archive.raspberrypi.org, but we need a GPG key for that.                #
#                                                                              #
# So we download the key, use it to install the package,                       #
# remove our temporary key and keep reusing the final one from the package...  #
# It's inconvenient but so be it...                                            #
################################################################################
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
declare TARGET_RELEASE="${TARGET_RELEASE:-}"

declare curl_args=(
    --fail
    --silent
    --show-error
    --location
)

################################################################################
#                                                                              #
################################################################################

function repositories::main() {

    ############################################################################
    # Configure apt itself                                                     #
    ############################################################################

    log::debug "Setup raspberry specific apt settings"

    install -m 644 files/50raspi /build/rootfs/etc/apt/apt.conf.d/

    ############################################################################
    # Configure apt proxy if set in env vars                                   #
    ############################################################################

    if [[ -n "${APT_PROXY}" ]]; then
        log::debug "Configuring apt proxy"

        install -m 644 files/51cache /build/rootfs/etc/apt/apt.conf.d/51cache

        target::replace "APT_PROXY" "${APT_PROXY}" \
            /build/rootfs/etc/apt/apt.conf.d/51cache
    else
        log::debug "Not configuring apt proxy"

        rm -f /build/rootfs/etc/apt/apt.conf.d/51cache
    fi

    ############################################################################
    # Configure GPG key for raspi.org                                          #
    ############################################################################

    curl_args=(--fail --silent --show-error --location)

    curl "${curl_args[@]}" \
        --output /tmp/raspberrypi.gpg \
        "https://archive.raspberrypi.com/debian/raspberrypi.gpg.key"

    log::debug "Configure GPG key for raspberry pi source repositories"

    gpg --dearmor </tmp/raspberrypi.gpg >/build/raspberrypi.gpg

    install -m 644 /build/raspberrypi.gpg \
        /build/rootfs/etc/apt/keyrings/raspberrypi.pgp

    ############################################################################
    # Setup apt sources for raspi.org                                          #
    ############################################################################

    log::debug "Setup rapi org apt sources"

    install -m 644 files/debian.sources /build/rootfs/etc/apt/sources.list.d/
    install -m 644 files/raspi.sources /build/rootfs/etc/apt/sources.list.d/

    log::debug "Replace placeholders in apt source files"

    target::replace "RELEASE" "${TARGET_RELEASE}" \
        /build/rootfs/etc/apt/sources.list.d/debian.sources

    target::replace "RELEASE" "${TARGET_RELEASE}" \
        /build/rootfs/etc/apt/sources.list.d/raspi.sources

    ############################################################################
    # In debian the default sources list is gone, so lets remove it if found   #
    ############################################################################

    if [[ -f /build/rootfs/etc/apt/sources.list ]]; then
        rm /build/rootfs/etc/apt/sources.list
    fi

    ############################################################################
    # Configure GPG key for log2ram                                            #
    ############################################################################

    log::debug "Installing azlux gpg key in keyring"

    curl "${curl_args[@]}" \
        --output /build/azlux-archive-keyring.gpg \
        "https://azlux.fr/repo.gpg"

    install -m 644 /build/azlux-archive-keyring.gpg \
        /build/rootfs/usr/share/keyrings/azlux-archive-keyring.gpg

    ############################################################################
    # Setup azlux sources                                                      #
    ############################################################################

    log::debug "Setup azlux apt sources file"

    install -m 644 files/azlux.sources /build/rootfs/etc/apt/sources.list.d/

    log::debug "Replace placeholders in apt source files"

    target::replace "RELEASE" "${TARGET_RELEASE}" \
        /build/rootfs/etc/apt/sources.list.d/azlux.sources

    ############################################################################
    # Configure GPG key for tailscale                                          #
    ############################################################################

    log::debug "Installing tailscale gpg key in keyring"

    curl "${curl_args[@]}" \
        --output /build/tailscale-archive-keyring.gpg \
        "https://pkgs.tailscale.com/stable/debian/${TARGET_RELEASE}.noarmor.gpg"

    install -m 644 /build/tailscale-archive-keyring.gpg \
        /build/rootfs/usr/share/keyrings/tailscale-archive-keyring.gpg

    ############################################################################
    # Setup tailscale sources                                                  #
    ############################################################################

    log::debug "Setup tailscale apt sources file"

    install -m 644 files/tailscale.sources /build/rootfs/etc/apt/sources.list.d/

    log::debug "Replace placeholders in apt source files"

    target::replace "RELEASE" "${TARGET_RELEASE}" \
        /build/rootfs/etc/apt/sources.list.d/tailscale.sources

    ############################################################################
    # Configure GPG key for syncthing                                          #
    ############################################################################

    log::debug "Installing gpg key for syncthing in keyring"

    curl "${curl_args[@]}" \
        --output /build/syncthing-archive-keyring.gpg \
        "https://syncthing.net/release-key.gpg"

    install -m 644 /build/syncthing-archive-keyring.gpg \
        /build/rootfs/usr/share/keyrings/syncthing-archive-keyring.gpg

    ############################################################################
    # Syncthing sources                                                        #
    ############################################################################

    log::debug "Setup syncthing sources file"

    install -m 644 files/syncthing.sources /build/rootfs/etc/apt/sources.list.d/

    ############################################################################
    # Configure GPG key for docker                                             #
    ############################################################################

    log::debug "Installing Docker gpg key in keyring"

    curl "${curl_args[@]}" \
        --output /build/docker-archive-keyring.gpg \
        "https://download.docker.com/linux/debian/gpg"

    install -m 644 /build/docker-archive-keyring.gpg \
        /build/rootfs/usr/share/keyrings/docker-archive-keyring.gpg

    ############################################################################
    # Docker sources                                                           #
    ############################################################################

    log::debug "Setup docker sources file"

    install -m 644 files/docker.sources /build/rootfs/etc/apt/sources.list.d/

    log::debug "Replace placeholders in apt source files"

    target::replace "RELEASE" "${TARGET_RELEASE}" \
        /build/rootfs/etc/apt/sources.list.d/docker.sources

    ############################################################################
    # Apt update                                                               #
    ############################################################################

    log::debug "Configure apt and install keyring"

    builder::on_chroot /build/rootfs <<-\EOF
        export DEBIAN_FRONTEND=noninteractive
        apt-get -qq --yes update --allow-releaseinfo-change
        apt-get -qq --yes install raspberrypi-archive-keyring
        apt-get -qq --yes dist-upgrade
EOF

    ############################################################################
    # Replace our temporary source gpg key with the longterm one               #
    ############################################################################

    # replace the downloaded one with the one from the package
    target::replace \
        "/etc/apt/keyrings/raspberrypi.pgp" \
        "/usr/share/keyrings/raspberrypi-archive-keyring.gpg" \
        /build/rootfs/etc/apt/sources.list.d/raspi.sources

    # Remove leftover downloaded keyring
    if [[ -f /build/rootfs/etc/apt/keyrings/raspberrypi.pgp ]]; then
        rm /build/rootfs/etc/apt/keyrings/raspberrypi.pgp
    fi

}

repositories::main "${@}" :0

################################################################################
#                                                                              #
################################################################################
