#!/usr/bin/env bash
# shellcheck disable=SC2155
set -e -u -o pipefail

# shellcheck source=/dev/null
source library.sh || exit 1

# Check if script is executed as root
if [[ "$(id -u || true)" != "0" ]]; then
    log::error "Please run as root" 1>&2
    exit 1
fi

################################################################################
# Global variables                                                             #
################################################################################

export TARGET_USER_PASS
export TARGET_USER_SSH_PUBKEY

export APT_PROXY
export QUILT_PATCHES
export TARGET_TEMP_REPO

################################################################################
# The trap function                                                            #
################################################################################

function builder::cleanup() {
    if [[ "${?}" -ne 0 ]]; then
        log::error "Build failed"
    else
        log::info "Build finished"
    fi

    builder::unmount /build/rootfs

    for img in /build/*.img; do
        builder::unmount_image "${img}"
    done
}

export -f builder::cleanup


################################################################################
# Run sub module                                                               #
################################################################################

function builder::submodule() {
    local subdirectory="${1}"
    shift
    local -a arguments=("${@}")
    shift

    log::info "Begin submodule: ${subdirectory}"

    pushd "${subdirectory}" >/dev/null

    for i in {00..99}; do

        #
        # Run debconf
        #
        if [[ -f "${i}-debconf" ]]; then
            log::info "Begin ${subdirectory}/${i}-debconf"
            builder::on_chroot /build/rootfs <<EOF
debconf-set-selections --verbose <<SELEOF
$(cat "${i}-debconf" || true)
SELEOF
EOF
            log::info "End ${subdirectory}/${i}-debconf"
        fi

        #
        # Run apt with recommends
        #
        if [[ -f "${i}-packages" ]]; then
            log::info "Begin ${subdirectory}/${i}-packages"
            local packages="$(sed -f /etc/remove-comments.sed <"${i}-packages")"

            if [[ -n "${packages}" ]]; then
                builder::on_chroot /build/rootfs <<EOF
apt-get -o Acquire::Retries=3 install --no-install-recommends -y ${packages}
EOF
            fi
            log::info "End ${subdirectory}/${i}-packages"
        fi

        #
        # Apply patches on config files
        #
        if [[ -d "${i}-patches" ]]; then
            log::info "Begin ${subdirectory}/${i}-patches"
            pushd /build >/dev/null

            rm -rf .pc
            rm -rf ./*-pc

            QUILT_PATCHES="${subdirectory}/${i}-patches"
            QUILT_PATCH_DIR="$(basename "${subdirectory}")-pc"

            mkdir -p "${QUILT_PATCH_DIR}"
            ln -snf "${QUILT_PATCH_DIR}" .pc
            quilt upgrade

            if [[ -e "${subdirectory}/${i}-patches/EDIT" ]]; then
                log::info "Dropping into bash to edit patches..."
                bash
            fi

            RC=0
            quilt push -a || RC=${?}

            if [[ -e "${subdirectory}/${i}-patches/EDIT" ]]; then
                log::info "Dropping into bash to edit patches..."
                bash
            fi

            case "${RC}" in
            0 | 2) ;;
            *)
                false
                ;;
            esac

            popd >/dev/null
            log::info "End ${subdirectory}/${i}-patches"
        fi

        #
        # Run shell commands
        #
        if [[ -x "${i}-run.sh" ]]; then
            log::info "Begin ${subdirectory}/${i}-run.sh"
            ./"${i}-run.sh" "${arguments[@]}"
            log::info "End ${subdirectory}/${i}-run.sh"
        fi
    done

    popd >/dev/null
    log::info "End ${subdirectory}"
}

export -f builder::submodule


################################################################################
# Print help output                                                            #
################################################################################

function builder::usage() {
    cat <<EOF

    Build the customized raspberry pi image

    Usage:
      build-image.sh --config <config> <arguments>

    Options:
     -c | --config         - Location of the config file to use
                             (Default: No config)

     -n | --image-name     - The name of the image file to build
                             (Default: pi-builder)

     -g | --git-hash       - The git hash of the image to build
                             (Default: retrieved from local repo)

     -q | --qemu           - Build a qemu image
     -d | --debug          - Debug

    Example:
      build-image.sh --all -c config

EOF

    exit 0
}

export -f builder::usage

################################################################################
# The main function                                                            #
################################################################################

function builder::main() {
    if [[ "${#}" -lt 1 ]]; then
        main::usage
    fi

    # Trap ctrl+c or exit
    trap builder::cleanup EXIT INT TERM

    # Define the default arguments
    local -a arguments=()

    # Define the default config file
    local config_file=""
    local git_hash=""
    local -i qemu=0

    # Parse command line arguments
    while [[ "${1:-}" != "" ]]; do
        case "${1}" in
        -d | --debug)
            set -x
            ;;

        -h | --help)
            main::usage
            ;;

        -c | --config)
            config_file="${2:-}"
            shift
            ;;

        -g | --git-hash)
            git_hash="${2:-}"
            shift
            ;;

        --qemu)
            qemu=1
            ;;

        *)
            arguments+=("${1:-}")
            ;;

        esac

        shift || true
    done

    # Get git_hash if not set
    if [[ -z "${git_hash}" ]]; then
        error::exit "Failed to retrieve git hash!"
    fi

    export TARGET_GIT_HASH="${git_hash}"

    #
    # Check for config file
    #
    if [[ -n "${config_file}" ]]; then

        # Ensure config file exists
        if [[ ! -f "${config_file}" ]]; then
            error::exit "Config file \"${config_file}\" not found!"
        fi

        # Ensure that the configuration file is an absolute path
        if ! config_file="$(realpath -s "${config_file}" || realpath "${config_file}")"; then
            error::exit "Config file ${config_file} not found"
        fi

        # Source the config file
        # shellcheck source=/dev/null
        source "${config_file}" || error::exit "Failed to source ${config_file}"
    fi

    #
    # Check for missing variables
    #
    if [[ -z "${TARGET_IMAGE_FILENAME:-}" ]]; then
        error::exit "Variable TARGET_IMAGE_FILENAME not set!"
    fi

    #
    # Create required directories
    #
    mkdir -p /build /cache /work /deploy

    #
    # Set some metadata variables
    #
    export TARGET_ARCH="${TARGET_ARCH:-arm64}"
    export TARGET_RELEASE=${TARGET_RELEASE:-bookworm}
    export TARGET_TIMEZONE="${TARGET_TIMEZONE:-Europe/London}"
    export TARGET_HOSTNAME=${TARGET_HOSTNAME:-raspberrypi}
    export TARGET_USER_NAME=${TARGET_USER_NAME:-pi}

    export TARGET_IMAGE_TIMESTAMP="${TARGET_IMAGE_TIMESTAMP:-"$(date +%Y-%m-%d-%H:%M:%s)"}"
    export TARGET_IMAGE_FILENAME="${TARGET_IMAGE_TIMESTAMP}-${TARGET_IMAGE_FILENAME:-"raspios-${TARGET_RELEASE}-${TARGET_ARCH}"}"

    export TARGET_DIST_REPO=${TARGET_DIST_REPO:-https://github.com/flapperdeflipper/build-pi-image}
    export TARGET_DIST_NAME=${TARGET_DIST_NAME:-Raspberry Pi reference}

    export WPA_COUNTRY="${WPA_COUNTRY:-}"
    export WPA_PASSWORD="${WPA_PASSWORD:-}"
    export WPA_SSID="${WPA_SSID:-}"

    export QUILT_NO_DIFF_INDEX=1
    export QUILT_NO_DIFF_TIMESTAMPS=1
    export QUILT_REFRESH_ARGS="-p ab"

    local pagesize="$(getconf PAGESIZE)"

    if [[ "${TARGET_ARCH}" == "armhf" ]] && [[ "${pagesize}" != "4096" ]]; then
        echo
        echo "ERROR: Building an ${TARGET_ARCH} image requires a kernel with a 4k page size (current: ${pagesize})"
        echo "On Raspberry Pi OS (64-bit), you can switch to a suitable kernel by adding the following to /boot/firmware/config.txt and rebooting:"
        echo
        echo "kernel=kernel8.img"
        echo "initramfs initramfs8 followkernel"
        echo
        exit 1
    fi

    log::info "Checking native ${TARGET_ARCH} executable support..."

    if ! arch-test -n "${TARGET_ARCH}" &>/dev/null; then
        log::info "Architecture of image is not the same as the host. Checking emulated support..."

        if ! arch-test "${TARGET_ARCH}" &>/dev/null; then
            log::error "No fallback mechanism found. Ensure your OS has binfmt_misc support enabled and configured."
            exit 1
        fi
    fi

    # Check if username is valid
    if [[ ! "${TARGET_USER_NAME}" =~ ^[a-z][-a-z0-9_]*$ ]]; then
        log::error "Invalid TARGET_USER_NAME: ${TARGET_USER_NAME}"
        exit 1
    fi

    # Check if apt proxy is accessible
    if [[ -n "${APT_PROXY:-}" ]] && ! curl --silent "${APT_PROXY:-}" >/dev/null; then
        log::error "Could not reach APT_PROXY server: ${APT_PROXY:-}"
        exit 1
    fi

    # Check if wifi pass is valid
    if [[ -n "${WPA_PASSWORD:-}" ]] && [[ "${#WPA_PASSWORD}" -lt 8 ]] || [[ "${#WPA_PASSWORD}" -gt 63 ]]; then
        log::error "WPA_PASSWORD must be between 8 and 63 characters"
        exit 1
    fi

    # Adjust the file name when image build is for QEMU
    if [[ "${qemu}" == "1" ]]; then
        TARGET_IMAGE_FILENAME="${TARGET_IMAGE_FILENAME}-qemu"
        log::info "QEMU is enabled, using filename: ${TARGET_IMAGE_FILENAME}"
    fi

    pushd /build >/dev/null

    if [[ "${-}" == *x* ]]; then
        arguments+=("--debug")
    fi

    if [[ "${qemu}" == "1" ]]; then
        arguments=("--qemu")
    fi

    log::info "Begin /build"
    builder::unmount /build/rootfs

    if [[ -d /build/rootfs ]]; then
        rm -rf /build/rootfs
    fi

    local -a subdirectories=()

    if [[ -z "${TARGET_MODULES}" ]] ||
        [[ "${TARGET_MODULES}" == '*' ]] ||
        [[ "${TARGET_MODULES}" == "all" ]]; then
        readarray -d '' -t subdirectories < <(find /work/builder -maxdepth 1 -type d -name '[0-9][0-9]-*' -print0 || true)
    else
        readarray -d ',' -t subdirectories <<<"${TARGET_MODULES}"
    fi

    for subdirectory in "${subdirectories[@]}"; do
        if [[ ! -d "${subdirectory}" ]] || [[ -f "${subdirectory}/SKIP" ]]; then
            log::warning "Skipping subdirectory ${subdirectory}"
            continue
        fi
        builder::submodule "${subdirectory}" "${arguments[@]}"
    done

    builder::unmount /build/rootfs

    popd >/dev/null

    log::info "End /build"

    return 0
}

builder::main "${@}"
