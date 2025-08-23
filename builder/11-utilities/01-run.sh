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
declare -a CURL_ARGS=("${CURL_ARGS:-}")

declare TARGET_ARCH="${TARGET_ARCH:-arm64}"
declare TARGET_RELEASE="${TARGET_RELEASE:-}"

declare INSTALL_TAILSCALE="${INSTALL_TAILSCALE:-}"
declare INSTALL_SYNCTHING="${INSTALL_SYNCTHING:-}"
declare INSTALL_CODESERVER="${INSTALL_CODESERVER:-}"
declare INSTALL_DOCKER="${INSTALL_DOCKER:-}"

################################################################################
# Install yq                                                                   #
################################################################################

log::debug "Installing YQ utility"

curl_args=(--fail --silent --show-error --location)

YQ="$(curl "${curl_args[@]}" https://api.github.com/repos/mikefarah/yq/releases/latest | jq -r .tag_name)"

curl "${curl_args[@]}" \
    --output /tmp/yq \
    "https://github.com/mikefarah/yq/releases/download/${YQ}/yq_linux_${TARGET_ARCH}"

install -m 755 /tmp/yq /build/rootfs/usr/local/bin/yq

################################################################################
# Prepare                                                                      #
################################################################################

declare -a packages=()
declare -a services=()

################################################################################
# Tailscale                                                                    #
################################################################################

if [[ -n "${INSTALL_TAILSCALE}" ]] && [[ "${INSTALL_TAILSCALE}" == yes ]]; then
    #
    # Create keyring if nonexistent
    #
    curl "${CURL_ARGS[@]}" "https://pkgs.tailscale.com/stable/debian/${TARGET_RELEASE}.noarmor.gpg" --output /build/tailscale-archive-keyring.gpg
    install -m 644 /build/tailscale-archive-keyring.gpg /build/rootfs/usr/share/keyrings/tailscale-archive-keyring.gpg

    #
    # Install tailscale apt repo
    #
    install -m 644 files/tailscale.sources /build/rootfs/etc/apt/sources.list.d/
    target::replace "RELEASE" "${TARGET_RELEASE}" /build/rootfs/etc/apt/sources.list.d/tailscale.sources

    cat >/build/rootfs/etc/sysctl.d/90-tailscale.conf <<EOF
net.ipv4.ip_forward = 1
net.ipv6.conf.all.forwarding = 1
EOF

    packages+=(
        tailscale
        tailscale-archive-keyring
    )

    services+=(
        tailscaled.service
    )

else
    log::warning "Tailscale installation is disabled! Set INSTALL_TAILSCALE=yes to install it in your image"
    exit 0
fi

################################################################################
# Syncthing                                                                    #
################################################################################

if [[ -n "${INSTALL_SYNCTHING}" ]] && [[ "${INSTALL_SYNCTHING}" == yes ]]; then
    #
    # Create keyring if nonexistent
    #
    curl "${CURL_ARGS[@]}" "https://syncthing.net/release-key.gpg" --output /build/syncthing-archive-keyring.gpg
    install -m 644 /build/syncthing-archive-keyring.gpg /build/rootfs/usr/share/keyrings/syncthing-archive-keyring.gpg

    #
    # Install syncthing apt repo
    #
    install -m 644 files/syncthing.sources /build/rootfs/etc/apt/sources.list.d/

    packages+=(
        syncthing
    )

else
    log::warning "Syncthing installation is disabled! Set INSTALL_SYNCTHING=yes to install it in your image"
    exit 0
fi

################################################################################
# Codeserver                                                                   #
################################################################################

if [[ -n "${INSTALL_CODESERVER}" ]] && [[ "${INSTALL_CODESERVER}" == yes ]]; then
    #
    # Create destdir if nonexistent
    #
    mkdir -p /build/rootfs/usr/src/codeserver

    #
    # Create keyring if nonexistent
    #
    curl "${CURL_ARGS[@]}" "https://pkgs.tailscale.com/stable/debian/${TARGET_RELEASE}.noarmor.gpg" --output /build/tailscale-archive-keyring.gpg
    install -m 644 /build/tailscale-archive-keyring.gpg /build/rootfs/usr/share/keyrings/tailscale-archive-keyring.gpg

    #
    # Get latest version
    #
    CODESERVER="$(curl "${CURL_ARGS[@]}" https://api.github.com/repos/coder/codeserver/releases/latest | jq -r .tag_name)"

    curl "${CURL_ARGS[@]}" "https://github.com/coder/code-server/releases/download/${CODESERVER}/code-server_${CODESERVER//v/}_${TARGET_ARCH}.deb" \
        --output "/build/rootfs/usr/src/codeserver/codeserver-${CODESERVER}.deb"

    #
    # Install codeserver
    #
    dpkg -i "/build/rootfs/usr/src/codeserver/codeserver-${CODESERVER}.deb"

else
    log::warning "Codeserver installation is disabled! Set INSTALL_CODESERVER=yes to install it in your image"
    exit 0
fi

################################################################################
# Docker                                                                       #
################################################################################

if [[ -n "${INSTALL_DOCKER}" ]] && [[ "${INSTALL_DOCKER}" == yes ]]; then
    #
    # Create keyring if nonexistent
    #
    curl "${CURL_ARGS[@]}" "https://download.docker.com/linux/debian/gpg" --output /build/docker-archive-keyring.gpg
    install -m 644 /build/docker-archive-keyring.gpg /build/rootfs/usr/share/keyrings/docker-archive-keyring.gpg

    #
    # Install docker apt repo
    #
    install -m 644 files/docker.sources /build/rootfs/etc/apt/sources.list.d/
    target::replace "RELEASE" "${TARGET_RELEASE}" /build/rootfs/etc/apt/sources.list.d/docker.sources

    packages+=(
        docker-ce
        docker-ce-cli
        docker-ce-rootless-extras
        containerd.io
        docker-compose-plugin
        docker-buildx-plugin
        docker-model-plugin
    )

    services+=(
        containerd.service
        docker.service
        docker.socket
    )

else
    log::warning "Docker installation is disabled! Set INSTALL_DOCKER=yes to install it in your image"
    exit 0
fi

################################################################################
# Install all packages                                                         #
################################################################################

if [[ "${#packages[@]}" -eq 0 ]]; then
    log::warning "No packages selected for installation!"
    exit 0
fi

#
# Install all packages
#
builder::on_chroot /build/rootfs <<EOF
export DEBIAN_FRONTEND=noninteractive

apt-get --yes update --allow-releaseinfo-change
apt-get --yes install --no-install-recommends ${packages[*]}
EOF

#
# Disable all services
#
for service in "${services[@]}"; do
    builder::on_chroot /build/rootfs <<EOF
systemctl disable ${service}
EOF
done
