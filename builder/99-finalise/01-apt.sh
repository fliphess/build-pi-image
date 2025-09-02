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

function apt::main() {
    ############################################################################
    # Create /etc/rpi-issue                                                    #
    ############################################################################

    log::debug "Generating /etc/rpi-issue"

    builder::update_issue /build/rootfs

    install -m 644 /build/rootfs/etc/rpi-issue /build/rootfs/boot/firmware/issue.txt

    ############################################################################
    # Update to the latest version, clean, autoremove and purge                #
    ############################################################################

    log::debug "Running cleanup and last package updates"

    builder::on_chroot /build/rootfs <<-EOF
    apt-get --yes update --allow-releaseinfo-change
    apt-get --yes dist-upgrade --no-install-recommends --auto-remove --purge
    apt-get --yes autoremove
    apt-get --yes clean
EOF

    ############################################################################
    # Remove apt cacher configuration                                          #
    ############################################################################

    log::debug "Removing apt-cacher configuration"
    rm -f /build/rootfs/etc/apt/apt.conf.d/51cache

    ############################################################################
    # Remove temporary apt sources file                                        #
    ############################################################################

    log::debug "Removing temporary apt repositories"
    rm -f /build/rootfs/etc/apt/sources.list.d/00-temp.list

    ############################################################################
    # Remove apt lists files                                                   #
    ############################################################################

    log::debug "Removing leftover apt lists and caches"

    find /build/rootfs/var/lib/apt/lists/ -type f -delete
    find /build/rootfs/var/cache/apt/archives/ -type f -name '*.deb' -delete

}

apt::main "${@}"

################################################################################
#                                                                              #
################################################################################
