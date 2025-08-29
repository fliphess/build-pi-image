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

################################################################################
# Get a timestamp for the image output                                         #
################################################################################

log::debug "Retrieve timestamp for image file"

declare timestamp="$(</build/rootfs/etc/build-time)"

################################################################################
# Set the destination image file                                               #
################################################################################

log::debug "Set the destination image file"

declare image_file=/build/image.img

################################################################################
# Set the output files                                                         #
################################################################################

if [[ "${*}" =~ --qemu ]]; then
    log::debug "QEMU is enabled, appending -qemu to image filename"

    declare deploy_name="debian-raspberry-pi-${TARGET_RELEASE}-${TARGET_ARCH}-pi-builder-${timestamp}-qemu.img.gz"
else
    declare deploy_name="debian-raspberry-pi-${TARGET_RELEASE}-${TARGET_ARCH}-pi-builder-${timestamp}.img.gz"
fi

################################################################################
# Set more output artifacts                                                    #
################################################################################

log::debug "Determine output artifacts locations"

declare deploy_image_file="/deploy/${deploy_name}"
declare deploy_image_sbom="/deploy/${deploy_name/.gz/.sbom.gz}"
declare deploy_image_info="/deploy/${deploy_name/.gz/.info.gz}"
declare deploy_image_bmap="/deploy/${deploy_name/.gz/.bmap.gz}"

################################################################################
# Compress the image file                                                      #
################################################################################

log::debug "Compressing image file"

pigz \
    --force -9 \
    "${image_file}" \
    --stdout \
    >"${deploy_image_file}"

log::info "IMAGE file is: ${deploy_image_file}"

################################################################################
#  Copy SBOM in place                                                          #
################################################################################

log::debug "Compresssing SBOM"

pigz \
    --force -9 \
    /build/image.sbom \
    --stdout \
    >"${deploy_image_sbom}"

log::info "SBOM file is: ${deploy_image_sbom}"

################################################################################
#  Copy INFO in place                                                          #
################################################################################

log::debug "Compresssing INFO"

pigz \
    --force -9 \
    /build/image.info \
    --stdout \
    >"${deploy_image_info}"

log::info "INFO file is: ${deploy_image_info}"

################################################################################
# Copy BMAP file in place                                                      #
################################################################################

log::debug "Compresssing BMAP"

pigz \
    --force -9 \
    /build/image.bmap \
    --stdout \
    >"${deploy_image_bmap}"

log::info "BMAP file is: ${deploy_image_bmap}"

################################################################################
#                                                                              #
################################################################################
