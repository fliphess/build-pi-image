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

function output::main() {
    ############################################################################
    # Get a timestamp for the image output                                     #
    ############################################################################

    log::debug "Retrieve timestamp for image file"

    declare timestamp="$(</build/rootfs/etc/devbox/build-time)"

    ############################################################################
    # Set the output files                                                     #
    ############################################################################

    declare suffix=""

    if [[ "${*}" =~ --qemu ]]; then
        log::debug "QEMU is enabled, appending -qemu to image filename"

        suffix="-qemu"
    fi

    declare deploy_name="PiOS-debian-${TARGET_RELEASE}-${TARGET_ARCH}-${timestamp}${suffix}.img.gz"

    ############################################################################
    # Compress the image file                                                  #
    ############################################################################

    if [[ -e /build/image.img ]]; then
        log::debug "Compressing image file"

        declare deploy_image_file="/deploy/${deploy_name}"

        pigz \
            --force -9 \
            /build/image.img \
            --stdout \
            >"${deploy_image_file}"

        log::info "IMAGE file is: ${deploy_image_file}"
    else
        log::warning "Not creating image file: --debug or file not found"
    fi

    ############################################################################
    #  Copy SBOM in place                                                      #
    ############################################################################

    if [[ ! "${*}" =~ --debug ]] && [[ -e /build/image.sbom ]]; then
        log::debug "Compresssing SBOM"

        declare deploy_image_sbom="/deploy/${deploy_name/.gz/.sbom.gz}"

        pigz \
            --force -9 \
            /build/image.sbom \
            --stdout \
            >"${deploy_image_sbom}"

        log::info "SBOM file is: ${deploy_image_sbom}"
    else
        log::warning "Not creating SBOM file: --debug or file not found"
    fi

    ############################################################################
    #  Copy INFO in place                                                      #
    ############################################################################

    if [[ ! "${*}" =~ --debug ]] && [[ -e /build/image.info ]]; then
        log::debug "Compresssing INFO"

        declare deploy_image_info="/deploy/${deploy_name/.gz/.info.gz}"

        pigz \
            --force -9 \
            /build/image.info \
            --stdout \
            >"${deploy_image_info}"

        log::info "INFO file is: ${deploy_image_info}"
    else
        log::warning "Not creating INFO file: --debug or file not found"
    fi

    ############################################################################
    # Copy BMAP file in place                                                  #
    ############################################################################

    if [[ ! "${*}" =~ --debug ]] && [[ -e /build/image.bmap ]]; then
        log::debug "Compresssing BMAP"

        declare deploy_image_bmap="/deploy/${deploy_name/.gz/.bmap.gz}"

        pigz \
            --force -9 \
            /build/image.bmap \
            --stdout \
            >"${deploy_image_bmap}"

        log::info "BMAP file is: ${deploy_image_bmap}"
    else
        log::warning "Not creating BMAP file: --debug or file not found"
    fi

}

output::main "${@}"

################################################################################
#                                                                              #
################################################################################
