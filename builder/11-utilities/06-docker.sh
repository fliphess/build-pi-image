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

function docker::main() {
    ############################################################################
    # Move docker /var/lib/docker dir to /home/docker                          #
    ############################################################################

    log::debug "Creating docker directory in /home/docker"

    install -v -m 0711 -d /build/rootfs/home/docker

    mkdir -p /build/rootfs/etc/systemd/system/docker.service.d

    cat >/build/rootfs/etc/systemd/system/docker.service.d/override.conf <<-EOF
[Service]
ExecStart=
ExecStart=/usr/bin/dockerd --data-root /home/docker -H fd:// --containerd=/run/containerd/containerd.sock
EOF

    # Remove leftovers
    if [[ -d /build/rootfs/var/lib/docker ]]; then
        rm -rf /build/rootfs/var/lib/docker
    fi

    #
    # Also set in config
    #
    cat >/build/rootfs/etc/docker/daemon.json <<-EOF
{
  "data-root": "/home/docker"
}
EOF

}

docker::main "${@}"

################################################################################
#                                                                              #
################################################################################
