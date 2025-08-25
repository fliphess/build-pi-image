#!/usr/bin/env bash
# shellcheck source=/dev/null disable=SC2155
set -eu -o pipefail

export script="$(basename "${0}")"
export workdir="$(realpath "$(dirname "${0}")")"
export cachedir="$(realpath "${HOME}/.cache/pi-builder")"

source docker/library.sh || exit 1

################################################################################
# Cleanup function                                                             #
################################################################################

function main::cleanup() {
    log::error "got CTRL+C... please wait 5s"

    docker stop -t 5 pi-builder
}

################################################################################
# Shell out into the container environment                                     #
################################################################################

function main::shell() {
    local git_hash="${1}"
    shift
    local config_file="${1}"
    shift
    local image_name="${1}"
    shift
    local shell_exec="${1}"
    shift

    local -a run_command=(
        /bin/bash
    )

    if [[ -n "${config_file}" ]] && [[ -f "${config_file}" ]]; then
        run_command+=(--rcfile "/config")
    fi

    log::info "Opening shell in container image"

    if [[ "${shell_exec}" -eq 1 ]]; then
        local running="$(docker ps --filter=name=pi-builder -q)"
        docker exec -ti "${running}" "${run_command[@]}"
    else
        docker::run "${git_hash}" "${config_file}" "${image_name}" "${run_command[@]}"
    fi
}

################################################################################
# Build the raspberry pi image                                                 #
################################################################################

function main::build_image() {
    local git_hash="${1}"
    shift
    local config_file="${1}"
    shift
    local qemu="${1}"
    shift
    local image_name="${1}"
    shift
    local arguments=("${@}")

    if [[ -z "${image_name}" ]]; then
        error::exit "Image name \"${image_name}\" not set!"
    fi

    log::info "Building raspberry pi image"

    # Form the build command we run inside the container
    local build_command=(
        dpkg-reconfigure qemu-user-static
        "&&"
        "(mount binfmt_misc -t binfmt_misc /proc/sys/fs/binfmt_misc || true)"
        "&&"
        "cd /build"
        "&&"
        build-image.sh
        --git-hash "${git_hash}"
        --config "/config"
        --cache-dir "/cache"
        --base-dir "/build"
    )

    if [[ -n "${config_file}" ]]; then
        build_command+=(--config /config)
    fi

    if [[ "${-}" == *x* ]]; then
        build_command+=(--debug)
    fi

    if [[ "${qemu}" -eq 1 ]]; then
        build_command+=(--qemu)
    fi

    build_command+=("${arguments[@]}")

    # Trap exit for cleanup function
    trap main::cleanup SIGINT SIGTERM

    # Run the build command in the background
    if ! docker::run "${git_hash}" "${config_file}" "${image_name}" "${build_command[*]}"; then
        log::error "Failed to build the image"
        return 0
    fi

    log::info "Done! Your image(s) should be in deploy/"

    return 0
}

################################################################################
# Build the container image                                                    #
################################################################################

function main::build_container() {
    local image="${1}"
    shift
    local tag="${1}"
    shift

    log::info "Building docker container builder"

    # Build the pi-builder container
    if ! docker::build "${image}" "${tag}"; then
        log::error "Container build failed"
        return 1
    fi

    return 0
}

################################################################################
# Run the image file using QEMU                                                #
################################################################################

function main::qemu_runner() {
    local image_file="${1}"
    shift
    local output_dir="$(mktemp -d --suffix=-qemu)"

    log::info "Starting image convertion for qemu emulation"

    if ! qemu::setup "${image_file}" "${output_dir}"; then
        log::error "Failed to run qemu::setup for image ${image_file}"
        return 1
    fi

    if ! qemu::runner "${output_dir}"; then
        log::error "Failed to run qemu::runner for dir ${output_dir}"
        return 1
    fi

    if ! qemu::cleanup "${output_dir}"; then
        log::error "Failed to run qemu::clean for dir ${output_dir}"
        return 1
    fi

    return 0
}

################################################################################
# Print help output                                                            #
################################################################################

function main::usage() {
    cat <<EOF

    Pi Builder is a customized raspberry pi image builder based on pi-gen.
    It uses cloud-init for most of the configuration and builds both images for
    raspberry pi hardware as well as emulated pi's in QEMU.

    Additionally it includes some build tools like a shell in the build
    container and somne other useful functionality to manipulate the build
    process and the output artifacts.

    Usage:
      ${script} --config <config> --<action> <arguments>

    Script functionality:
      --build                   - Build the raspberry pi image
      --build-container         - Build the container environment
      --shell                   - Run a shell in the container environment

      -r | --qemu-run           - Run an already build image using qemu
      -a | --all                - Build the container and then the image

    Options:
      -c | --config             - Location of the config file to use
                                  (Default: No config)

      -n | --image-name         - The name of the image file to build
                                  (Default: pi-builder)

      -g | --git-hash           - The git hash of the image to build
                                  (Default: retrieved from local repo)

      -b | --base-image         - The base image to build in
                                  (Default: debian:trixie)

      -q | --qemu               - Build a qemu image instead of a raspberry hw image
                                  (Default: disabled)

      -i | --qemu-image         - Run this already build image in qemu

      -h | --help               - Show this help menu
      --debug                   - Verbose debug output


    Example:
      # Build a raspberry pi image
      \$ ${script} --build

      # Build the pi image using a custom config
      \$ ${script} --build --config ./some-config

      # Build a qemu pi image
      \$ ${script} --build --qemu

      # Build the build container
      \$ ${script} --build-container

      # Build the container followed by building the pi image
      \$ ${script} --build-container --build
      \$ ${script} --all

      # Open a shell in the build container
      \$ ${script} --shell

      # Build the container and open a shell
      \$ ${script} --build-container --shell

      # Start the qemu runner
      \$ ${script} --qemu-run --qemu-image deploy/raspberry64-qemu.img.gz
EOF

    exit 0
}

################################################################################
# The main function
################################################################################

function main() {
    if [[ "${#}" -lt 1 ]]; then
        main::usage
    fi

    # Define the default arguments
    local -a arguments=()

    local base_image=debian
    local base_tag=trixie

    local image_name="pi-builder"

    # Define the default config file
    local config_file=""
    local git_hash="${TARGET_GIT_HASH:-}"

    local -i build=0
    local -i shell=0
    local -i shell_exec=0
    local -i build_container=0
    local -i cleanup=0

    local -i qemu=0
    local -i qemu_run=0
    local qemu_image=""

    # Parse command line arguments
    while [[ "${1:-}" != "" ]]; do
        case "${1}" in
        --debug)
            set -x
            ;;

        -h | --help)
            main::usage
            ;;

        --build)
            build=1
            ;;

        --shell)
            shell=1
            ;;

        --exec)
            shell=1
            shell_exec=1
            ;;

        --build-container)
            build_container=1
            ;;

        --cleanup)
            cleanup=1
            ;;

        -a | --all)
            build=1
            build_container=1
            ;;

        -c | --config)
            config_file="${2:-}"
            shift
            ;;

        -n | --image-name)
            image_name="${2:-}"
            shift
            ;;

        -b | --base-image)
            base_image="${2:-}"
            shift
            ;;

        -t | --tag)
            base_tag="${2:-}"
            shift
            ;;

        -g | --git-hash)
            git_hash="${2:-}"
            shift
            ;;

        -q | --qemu)
            qemu=1
            ;;

        -r | --qemu-run)
            qemu_run=1
            ;;

        -i | --qemu-image)
            qemu_image="${2:-}"
            shift
            ;;

        *)
            arguments+=("${1:-}")
            ;;

        esac

        shift || true
    done

    # If no action is given: Bail out
    if [[ "$((shell + build_container + build + qemu_run + cleanup))" -eq 0 ]]; then
        main::usage
    fi

    # Check for cachedir and create if not found
    if [[ "$((build + shell))" -gt 0 ]]; then
        if [[ ! -d "${cachedir}" ]]; then
            mkdir -p "${cachedir}"
        fi
    fi

    # Check input arguments
    if [[ $((shell + qemu_run)) -gt 1 ]]; then
        log::error "Cannot use --shell and --qemu-run together: Pick one :)"
        main::usage
    fi

    # Check QEMU arguments
    if [[ "${qemu_run}" -eq 1 ]] && { [[ -z "${qemu_image}" ]] || [[ ! -f "${qemu_image}" ]]; }; then
        log::error "Cannot use --qemu-run without an existing image! Use: --qemu-image"
        main::usage
    fi

    if [[ "${qemu_run}" -eq 1 ]] && [[ ! "${qemu_image}" =~ -qemu.img ]]; then
        log::error "Missing qemu suffix in image name: Are you sure this image is build for qemu?"
        return 1
    fi

    # Get git_hash if not set
    if [[ -z "${git_hash}" ]]; then
        if ! git_hash="$(git rev-parse HEAD)"; then
            error::exit "Failed to retrieve git hash!"
        fi
    fi

    if [[ -n "${config_file}" ]]; then

        # Ensure config file exists
        if [[ ! -f "${config_file:-}" ]]; then
            error::exit "Config file \"${config_file}\" not found!"
        fi

        # Ensure that the configuration file is an absolute path
        if ! config_file="$(realpath -s "${config_file}" || realpath "${config_file}")"; then
            error::exit "Config file ${config_file} not found"
        fi

        # Source the config file
        source "${config_file}" || error::exit "Failed to source ${config_file}"
    fi

    # Verify docker is working
    if ! docker::is_up; then
        error::exit "Error connecting to docker"
    fi

    # Run cleanup
    if [[ "${cleanup}" -eq 1 ]]; then
        docker::remove
    fi

    # Build container on request
    if [[ "${build_container}" -eq 1 ]]; then
        if ! main::build_container "${base_image}" "${base_tag}"; then
            return 1
        fi
    fi

    # Run build command
    if [[ "${build}" -eq 1 ]]; then
        if ! main::build_image \
            "${git_hash}" \
            "${config_file}" \
            "${qemu}" \
            "${image_name}" \
            "${arguments[*]}"; then
            return 1
        fi
    fi

    # Shell out
    if [[ "${shell}" -eq 1 ]]; then
        if ! main::shell \
            "${git_hash}" \
            "${config_file}" \
            "${image_name}" \
            "${shell_exec}"; then
            return 1
        fi

    elif [[ "${qemu_run}" -eq 1 ]]; then
        if ! main::qemu_runner "${qemu_image}"; then
            return 1
        fi
    fi

    return 0

}

main "${@}"
