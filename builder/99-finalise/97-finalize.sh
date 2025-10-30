#!/usr/bin/env bash
# shellcheck disable=SC2155
set -e -u -o pipefail

# Enable debug mode when given
if [[ "${*}" =~ --debug ]]; then
    set -x
fi

# shellcheck source=/dev/null
source library.sh || exit 1

# shellcheck source=/dev/null
source /config || exit 1

# Placeholders for global variables
declare TARGET_ARCH="${TARGET_ARCH:-}"
declare TARGET_RELEASE="${TARGET_RELEASE:-}"
declare TARGET_USER_NAME="${TARGET_USER_NAME:-}"

function finalize::main() {

    ############################################################################
    # Get a timestamp for the image output                                     #
    ############################################################################

    log::debug "Retrieve timestamp for image file"

    declare timestamp="$(</build/rootfs/etc/devbox/build-time)"

    ############################################################################
    # Create SBOM                                                              #
    ############################################################################

    if [[ ! "${*}" =~ --debug ]]; then
        log::debug "Generating SBOM file"

        syft scan dir:"/build/image" \
            --base-path=/build/image \
            --source-name=/build/image.img \
            --source-version="${timestamp}" \
            -o spdx-json=/build/image.sbom
    fi

    ############################################################################
    # Create INFO                                                              #
    ############################################################################

    if [[ ! "${*}" =~ --debug ]]; then
        log::debug "Generating INFO file"

        local firmware_url="https://github.com/raspberrypi/firmware"

        cp /build/image/etc/rpi-issue /build/image.info

        {
            if [[ -f /build/image/usr/share/doc/raspberrypi-kernel/changelog.Debian.gz ]]; then

                firmware="$(
                    zgrep "firmware as of" /build/image/usr/share/doc/raspberrypi-kernel/changelog.Debian.gz |
                        head -n1 |
                        sed -n 's|.* \([^ ]*\)$|\1|p'
                )"

                kernel="$(curl -s -L "${firmware_url}/raw/${firmware}/extra/git_hash")"
                uname="$(curl -s -L "${firmware_url}/raw/${firmware}/extra/uname_string7")"

                printf "\n\nFirmware: ${firmware_url}/tree/%s\n" "${firmware}"
                printf "Kernel: https://github.com/raspberrypi/linux/tree/%s\n" "${kernel}"
                printf "Uname string: %s\n" "${uname}"
            fi

            printf "\nPackages:\n"
            dpkg -l --root /build/image

        } >>/build/image.info
    fi

    ############################################################################
    # Get root dev                                                             #
    ############################################################################

    ROOT_DEV="$(findmnt -n -o SOURCE --target /build/image)"
    HOME_DEV="$(findmnt -n -o SOURCE --target /build/image/home)"

    ############################################################################
    # Unmount root filesystem                                                  #
    ############################################################################

    log::debug "Unmounting filesystems"

    builder::unmount /build/image

    ############################################################################
    # Make root filesystem sparse: Zero out partitions                         #
    ############################################################################

    log::debug "Making image root filesystem sparse: Zero out partitions"

    zerofree "${ROOT_DEV}"
    zerofree "${HOME_DEV}"

    ############################################################################
    # Unmount image file                                                       #
    ############################################################################

    log::debug "Unmounting image file"

    builder::unmount_image
    losetup --detach-all

    ############################################################################
    # Create BMAP                                                              #
    ############################################################################

    # Create bmap file afterwards if not in debug mode
    if [[ ! "${*}" =~ --debug ]]; then
        if hash bmaptool 2>/dev/null; then
            log::debug "Creating BMAP file"
            bmaptool create -o /build/image.bmap /build/image.img
        fi
    fi
}

finalize::main "${@}"

################################################################################
#                                                                              #
################################################################################
