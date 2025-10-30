#!/bin/bash -e
# shellcheck disable=SC2155,SC2312,SC2120
set -e -u -o pipefail

################################################################################
# Placeholder variables                                                        #
################################################################################

export APT_PROXY="${APT_PROXY:-}"

export TARGET_QEMU_KERNEL=kernel8.img
export TARGET_QEMU_DRIVER=bcm2711-rpi-4-b.dtb
export TARGET_QEMU_INITRD=initramfs8

export TARGET_ARCH="${TARGET_ARCH:-}"
export TARGET_DIST_NAME="${TARGET_DIST_NAME:-}"
export TARGET_DIST_REPO="${TARGET_DIST_REPO:-}"
export TARGET_RELEASE="${TARGET_RELEASE:-}"
export TARGET_MODULES="${TARGET_MODULES:-}"
export TARGET_GIT_HASH="${TARGET_GIT_HASH:-}"

################################################################################
# Logger functions                                                             #
################################################################################

#
# Logger message formatter
#
function log::formatter() {
    local timestamp level logline

    timestamp="$(date +"[%T]")"
    level="${1}"
    shift

    case "${level}" in
        ERROR)   color="\e[1;91m" ;;
        INFO)    color="\e[1;32m" ;;
        WARNING) color="\e[1;33m" ;;
        TRACE)   color="\e[1;90m" ;;
        DEBUG)   color="\e[1;94m" ;;
        *)       color="\e[1;90m" ;;
    esac

    logline=(
        "${color}[+]\e[0m"
        "\e[1m\e[1;97m%s\e[0m"
        "-"
        "${color}%-7s\e[0m"
        "%-25s"
        "-"
        "%s\e[0m\n"
    )

    # shellcheck disable=SC2059
    printf \
        "${logline[*]}" \
        "${timestamp}" \
        "${level}" \
        "${FUNCNAME[2]}"  \
        "${*}" \
        &>/dev/stderr
}


#
# Debug logger function
#
function log::debug()   { log::formatter DEBUG "${@}"; }
function log::info()    { log::formatter INFO "${@}"; }
function log::warning() { log::formatter WARNING "${@}"; }
function log::error()   { log::formatter ERROR "${@}"; }

#
# Info logger function
#

export -f log::debug
export -f log::info
export -f log::warning
export -f log::error

#
# Exit error function
#
function error::exit() {
    log::error "${*}"
    exit 1
}

function exit::error() { error::exit "${@}"; }

export -f error::exit
export -f exit::error

################################################################################
# Docker functions                                                             #
################################################################################

#
# Test if docker is working
#
function docker::is_up() {
    if ! chronic docker ps; then
        log::error "Error connecting to docker:"
        return 1
    fi

    log::info "OK: Docker is responding"

    return 0
}

export -f docker::is_up

#
# Build the docker container
#
function docker::build() {
    local image="${1}"
    shift
    local tag="${1}"
    shift

    local -a command_line=(
        --build-arg BASE_IMAGE="${image}"
        --build-arg BASE_TAG="${tag}"
        --tag pi-builder
        --file "./docker/Dockerfile"
    )

    if [[ -n "${APT_PROXY}" ]]; then
        command_line+=(--build-arg APT_PROXY="${APT_PROXY:-}")
    fi

    chronic docker build "${command_line[@]}" .
}

export -f docker::build

#
# Remove the docker container
#

function docker::remove() {
    local -a containers

    readarray -d '' -t containers < <(
        docker ps --filter='name=pi-builder-*' -q
    )

    for container in "${containers[@]}"; do
        command docker rm -vf "${container}"
    done
}

export -f docker::remove

#
# Run the build pi image script in a docker container
#

function docker::run::raw() {
    local cmd="${1}"
    shift
    local -a docker_cli=("${@}")

    command docker run "${docker_cli[@]}" bash -e -o pipefail -c "${cmd}"
}

function docker::run() {
    local git_hash="${1}"
    shift
    local config_file="${1}"
    shift
    local image_name="${1}"
    shift
    local cmd="${*}"
    shift

    local timestamp="$(date +%Y%m%d%H%S)"
    local deploy_dir_full_path="$(realpath -s ./deploy || realpath ./deploy)"

    local -a docker_cli=(
        --name "${image_name}-${timestamp}"
        --rm
        --tty
        --interactive
        --hostname pi-builder
        --privileged
        --env "TARGET_GIT_HASH=${git_hash}"
        --volume "${HOME}/.cache/pi-builder:/cache:rw"
        --volume "${deploy_dir_full_path}:/deploy:rw"
    )

    if [[ -n "${config_file}" ]]; then
        docker_cli+=(--volume "${config_file}":/config:ro)
    fi

    # Add image name last ;)
    docker_cli+=("${image_name}")

    #
    # Build the image in a container
    #
    docker::run::raw "${cmd}" "${docker_cli[@]}"
}

export -f docker::run

################################################################################
# Unmount mount                                                                #
################################################################################

function builder::unmount() {

    if [[ -z "${1:-}" ]]; then
        local directory="${PWD}"
    else
        local directory="${1}"
    fi

    for i in {1..6}; do
        log::info "Trying to unmount all mountpoints in ${directory}"

        if awk "\$2 ~ /^${directory//\//\\/}/ {print \$2}" /etc/mtab |
            sort -r |
            xargs -r umount; then
            break

        elif [[ "${i}" -eq 6 ]]; then
            log::error "Failed to unmount ${directory}. Do not try to delete this directory while it contains mountpoints!"
            return 1
        fi

        log::info "Retrying (${i}/5)..."

        sleep 1
    done
}

export -f builder::unmount

################################################################################
# Unmount image file                                                           #
################################################################################

function builder::unmount_image() {
    local loop_device

    if command -v udevadm >/dev/null 2>&1; then
        udevadm settle 10
    else
        sleep 1
    fi

    loop_device=$(losetup -n -O NAME -j /build/image.img)

    if [[ -n "${loop_device}" ]]; then
        for part in "${loop_device}"p*; do
            directory=$(findmnt -n -o target -S "${part}" || true)

            if [[ -n "${directory}" ]]; then
                log::info "Unmounting ${directory}"

                builder::unmount "${directory}"
            fi
        done

        log::info "Deleting loop back device ${loop_device}"
        losetup -d "${loop_device}"
    fi
}

export -f builder::unmount_image

################################################################################
# Run in chroot                                                                #
################################################################################

function builder::on_chroot() {
    local rootfs="${1:-/build/rootfs}"
    shift || true

    # Mount /proc in chroot
    if ! mount | grep -q "$(realpath "${rootfs}"/proc)"; then
        mount -t proc proc "${rootfs}/proc"
    fi

    # Mount /dev in chroot
    if ! mount | grep -q "$(realpath "${rootfs}"/dev)"; then
        mount --bind /dev "${rootfs}/dev"
    fi

    # Mount /dev/pts in chroot
    if ! mount | grep -q "$(realpath "${rootfs}"/dev/pts)"; then
        mount --bind /dev/pts "${rootfs}/dev/pts"
    fi

    # Mount /sys in chroot
    if ! mount | grep -q "$(realpath "${rootfs}"/sys)"; then
        mount --bind /sys "${rootfs}/sys"
    fi

    # Mount /run as tmpfs in chroot
    if ! mount | grep -q "$(realpath "${rootfs}"/run)"; then
        mount -t tmpfs tmpfs "${rootfs}/run"
    fi

    # Mount /tmp as tmpfs in chroot
    if ! mount | grep -q "$(realpath "${rootfs}"/tmp)"; then
        mount -t tmpfs tmpfs "${rootfs}/tmp"
    fi

    # shellcheck disable=SC2248
    capsh --drop=cap_setfcap --chroot="${rootfs}/" -- -e "${@}"
}

export -f builder::on_chroot

################################################################################
# Bootstrap functions                                                          #
################################################################################

#
# Run debootstrap to install the base file system
#

function builder::bootstrap() {
    local destination="${1}"
    shift

    local mirror="${DEBIAN_MIRROR:-"http://deb.debian.org/debian/"}"
    local bootstrap_command=debootstrap

    local -a bootstrap_arguments=(
        --arch "${TARGET_ARCH}"
        --include gnupg
        --components "main,contrib,non-free"
        --exclude="info,ifupdown"
        --cache-dir /cache
        --merged-usr
        --include=ca-certificates
        "${TARGET_RELEASE}"
        "${destination}"
        "${mirror}"
    )

    export http_proxy="${APT_PROXY}"
    printf -v bootstrap_arguments_string '%q ' "${bootstrap_arguments[@]}"

    capsh --drop=cap_setfcap -- -c "'${bootstrap_command}' ${bootstrap_arguments_string}" || true

    if [[ -d "${destination}/debootstrap" ]] && ! rmdir "${destination}/debootstrap"; then
        cp "${destination}/debootstrap/debootstrap.log" /deploy/
        log::error "bootstrap failed: please check debootstrap.log"
        return 1
    fi
}

################################################################################
# Update file in root fs                                                       #
################################################################################

function target::replace() {
    local first="${1}"
    shift
    local second="${1}"
    shift
    local filename="${1}"
    shift

    if [[ ! -f "${filename}" ]]; then
        error::exit "Filename ${filename} not found!"
    fi

    sed "${filename}" -i -e "s|${first}|${second}|g"

    return "${?}"
}

export -f target::replace

################################################################################
# Add release and repo in /etc/rpi-issue                                       #
################################################################################

function builder::update_issue() {
    local rootfs="${1}"
    shift

    local -a banner=(
        "BUILD_TIME=\"$(date)\""
        "BUILD_NOTE=\"Generated using pi-builder\""
        "BUILD_ARCH=\"${TARGET_ARCH}\""
        "BUILD_RELEASE=\"${TARGET_RELEASE}\""
        "BUILD_REPO=\"${TARGET_DIST_REPO}\""
        "DIST_NAME=\"${TARGET_DIST_NAME}\""
        "GIT_HASH=\"${TARGET_GIT_HASH}\""
    )

    printf "%s\n" "${banner[@]}" >"${rootfs}/etc/rpi-issue"
}

export -f builder::update_issue

################################################################################
# Create loopback device                                                       #
################################################################################

function builder::ensure_next_loopdev() {
    local loopdev loopmaj

    loopdev="$(losetup -f)"
    loopmaj="$(echo "${loopdev}" | sed -E 's/.*[^0-9]*?([0-9]+)$/\1/')"

    [[ -b "${loopdev}" ]] || mknod "${loopdev}" b 7 "${loopmaj}"
}

export -f builder::ensure_next_loopdev

################################################################################
# Create partitioning                                                          #
################################################################################

function builder::ensure_loopdev_partitions() {
    local loop="${1:?loop device required}"
    local partition majmin

    # Use process substitution so the while-loop runs in the current shell
    while read -r partition majmin; do
        if [[ -z "${partition}" || -z "${majmin}" ]]; then
            continue
        fi

        if [[ ! -b "/dev/${partition}" ]]; then
            mknod "/dev/${partition}" b "${majmin%:*}" "${majmin#*:}" || true
        fi

    done < <(lsblk -r -n -o "NAME,MAJ:MIN" "${loop}" | grep -v "^${loop#/dev/} " || true)

    # Give udev a chance to create device nodes
    if command -v udevadm >/dev/null 2>&1; then
        udevadm settle 10 >/dev/null 2>&1 || true
    else
        sleep 1
    fi
}

export -f builder::ensure_loopdev_partitions

################################################################################
# Create loopdev device                                                        #
################################################################################

function builder::get_ready_loopdev() {
    local max=15
    local tries=0
    local loop

    until [[ "${tries}" -ge "${max}" ]]; do
        losetup --detach-all
        loop="$(losetup --show --find --partscan /build/image.img)"
        builder::ensure_loopdev_partitions "${loop}"

        local all_ready=true

        for part in "${loop}p1" "${loop}p2" "${loop}p3"; do
            if [[ ! -b "${part}" ]] || ! dd if="${part}" bs=512 count=1 of=/dev/null status=none 2>/dev/null; then
                all_ready=false
                break
            fi
        done

        if [[ "${all_ready}" == true ]]; then
            echo "${loop}"
            return 0
        fi

        losetup -d "${loop}" 2>/dev/null || true

        sleep 5

        ((tries++))
    done

    exit::error "ERROR: Partition devices not found or not ready after ${max} attempts"
}

export -f builder::get_ready_loopdev

################################################################################
# Fsck and resize partition                                                    #
################################################################################

function builder::fsck_and_resize_partition() {

    local part_num="${1:?part number required}"
    local target_bytes="${2:-}"

    local max_attempts=10
    local attempt=0
    local loopdev partdev wait bsize dev_bytes dev_blocks target_blocks ready rc

    # disable errexit locally; handle errors explicitly
    set +e

    while ((attempt < max_attempts)); do
        # attach image to a loop device (capture stdout)
        loopdev="$(losetup --find --show --partscan /build/image.img 2>/dev/null)"
        rc=$?
        if ((rc != 0)) || [[ -z "${loopdev}" ]]; then
            ((attempt++))
            sleep 1
            continue
        fi

        # ensure partition nodes are (re)created; ignore its exit code here
        builder::ensure_loopdev_partitions "${loopdev}" >/dev/null 2>&1 || true
        partdev="${loopdev}p${part_num}"

        # wait for the partition node to appear and be readable
        ready=false
        wait=0
        while ((wait < 30)); do
            if [[ -n "${partdev:-}" ]] && [[ -b "${partdev}" ]]; then
                dd if="${partdev}" bs=512 count=1 of=/dev/null status=none 2>/dev/null
                rc=$?
                if ((rc == 0)); then
                    ready=true
                    break
                fi
            fi
            # probe & settle without failing the function
            partprobe "${loopdev}" >/dev/null 2>&1 || true
            if command -v udevadm >/dev/null 2>&1; then
                udevadm settle 1 >/dev/null 2>&1 || true
            else
                sleep 1
            fi
            sleep 1
            ((wait++))
        done

        if [[ "${ready}" != true ]]; then
            log::warning "Partition ${partdev:-<unset>} not ready after ${wait}s, retrying"
            losetup -d "${loopdev}" >/dev/null 2>&1 || true
            ((attempt++))
            sleep 1
            continue
        fi

        # run non-interactive fsck; retry on failure
        e2fsck -f -y "${partdev}" >/dev/null 2>&1
        rc=$?
        if ((rc != 0)); then
            log::warning "e2fsck failed on ${partdev}, retrying"
            losetup -d "${loopdev}" >/dev/null 2>&1 || true
            ((attempt++))
            sleep 1
            continue
        fi

        # resize logic
        if [[ -n "${target_bytes}" ]]; then
            bsize="$(dumpe2fs -h "${partdev}" 2>/dev/null | awk -F': *' '/Block size/ {print $2; exit}')"
            bsize="${bsize:-4096}"

            dev_bytes="$(blockdev --getsize64 "${partdev}" 2>/dev/null)"
            if [[ -z "${dev_bytes}" ]]; then
                log::warning "blockdev failed for ${partdev}, retrying"
                losetup -d "${loopdev}" >/dev/null 2>&1 || true
                ((attempt++))
                sleep 1
                continue
            fi

            dev_blocks=$((dev_bytes / bsize))
            target_blocks=$((target_bytes / bsize))

            if ((target_blocks > dev_blocks)); then
                log::warning "Requested target (${target_blocks}) > device blocks (${dev_blocks}), skipping resize"
            else
                # one-block slack to avoid off-by-one issues
                if ((target_blocks > 1)); then
                    target_blocks=$((target_blocks - 1))
                fi
                resize2fs -f "${partdev}" "${target_blocks}" >/dev/null 2>&1
                rc=$?
                if ((rc != 0)); then
                    log::warning "resize2fs failed on ${partdev}, retrying"
                    losetup -d "${loopdev}" >/dev/null 2>&1 || true
                    ((attempt++))
                    sleep 1
                    continue
                fi
            fi
        else
            resize2fs -M "${partdev}" >/dev/null 2>&1
            rc=$?
            if ((rc != 0)); then
                log::warning "minimal resize failed on ${partdev}, retrying"
                losetup -d "${loopdev}" >/dev/null 2>&1 || true
                ((attempt++))
                sleep 1
                continue
            fi
        fi

        # success
        losetup -d "${loopdev}" >/dev/null 2>&1 || true
        # restore errexit before returning
        set -e
        return 0
    done

    # restore errexit and fail
    set -e
    echo "ERROR: Partition ${partdev:-<unset>} not ready or fsck/resize failed after ${max_attempts} attempts" >&2
    return 1
}

export -f builder::fsck_and_resize_partition

################################################################################
# Qemu image functions                                                         #
################################################################################

#
# Get the uncompressed filename of the boot image
#
function image::filename() {
    local output_dir="${1}"
    shift

    echo "${output_dir}/image.img"
}

export -f image::filename

#
# Uncompress a img.gz file
#
function image::decompress() {
    local input_file="${1}"
    shift

    if ! pigz \
        -6 \
        --decompress \
        --synchronous \
        --keep \
        --force \
        "${input_file}"; then
        log::error "Failed decompressing image file ${input_file}"
        return 1
    fi

    return 0
}

export -f image::decompress

#
# Convert the image file into a QCOW volume
#
function image::convert() {
    local output_dir="${1}"
    shift

    local image_file="$(image::filename "${output_dir}")"
    local qcow_output_file="${image_file}.qcow"

    if ! qemu-img convert -f raw -O qcow2 "${image_file}" "${qcow_output_file}"; then
        log::error "Failed converting image to qcow format"
        return 1
    fi

    if ! qemu-img resize -f qcow2 "${qcow_output_file}" "${QEMU_IMAGE_SIZE:-8G}"; then
        log::error "Failed resizing qcow image ${qcow_output_file} to ${QEMU_IMAGE_SIZE:-8G}"
        return 1
    fi

    return 0
}

export -f image::convert

#
# Mount image file
#
function image::mount() {
    local input_file="${1}"
    shift

    if [[ ! -x "$(command -v hdiutil)" ]]; then
        error::exit "hdiutil not found!"
    fi

    if ! output="$(
        hdiutil attach -imagekey diskimage-class=CRawDiskImage "${input_file}" |
            grep 'Windows_FAT_32' |
            sed 's/.*\t//'
    )"; then
        log::error "Failed to attach image ${input_file}!"
        return 1
    fi

    echo "${output}"
    return 0
}

export -f image::mount

#
# Unmount image file
#
function image::unmount() {
    local mount="${1}"
    shift

    if ! chronic hdiutil detach "${mount}"; then
        log::error "Failed to detail image mount: ${mount}"
        return 1
    fi

    return 0
}

export -f image::unmount

#
# Extract the required files from the image
#
function image::files_extract() {
    local output_dir="${1}"
    shift

    local image_filename="$(image::filename "${output_dir}")"
    local image_mount_dir="$(image::mount "${image_filename}")"

    for file in "${TARGET_QEMU_KERNEL}" "${TARGET_QEMU_DRIVER}" "${TARGET_QEMU_INITRD}"; do
        if [[ -f "${image_mount_dir}/${file}" ]]; then
            cp "${image_mount_dir}/${file}" "${output_dir}"/
        else
            log::error "Missing file: ${file}"
            return 1
        fi
    done

    if ! image::unmount "${image_mount_dir}"; then
        log::error "Failed to unmount ${image_mount_dir}"
        return 1
    fi
}

export -f image::files_extract

#
# Patch the driver file
#

function image::driver_patch() {
    local output_dir="${1}"
    shift
    local workdir="${workdir:-}"

    if [[ ! -f "${output_dir}/${TARGET_QEMU_DRIVER}" ]]; then
        log::error "Driver file ${TARGET_QEMU_DRIVER} not found!"
        return 1
    fi

    local dts_file="${output_dir}/${TARGET_QEMU_DRIVER/.dtb/.dts}"
    local dtb_file="${output_dir}/${TARGET_QEMU_DRIVER}"

    if ! chronic dtc \
        --quiet \
        --in-format dtb \
        --out-format dts \
        --out "${dts_file}" \
        "${dtb_file}"; then

        log::error "Failed to convert ${dtb_file} into a dts file"
        return 1
    fi

    pushd "${output_dir}" >/dev/null

    if ! chronic patch -p1 <"${workdir}/docker/bcm2711-rpi-4-b.dts.patch"; then
        log::error "Failed to patch driver file"
        return 1
    fi

    if ! chronic dtc \
        --quiet \
        --in-format dts \
        --out-format dtb \
        --out "${dtb_file}" \
        "${dts_file}"; then

        log::error "Failed to convert ${dts_file} into a dtb file"
        return 1
    fi

    popd >/dev/null

    chmod +x "${dtb_file}"
}

################################################################################
# Qemu runner                                                                  #
################################################################################

#
# Cleanup image leftovers
#
function qemu::cleanup() {
    local output_dir="${1}"
    shift

    if [[ -n "${output_dir}" ]] &&
        [[ -d "${output_dir}" ]] &&
        {
            [[ "${output_dir}" =~ ^/var/folders ]] ||
                [[ "${output_dir}" =~ ^/tmp ]]
        }; then
        rm -rf "${output_dir}"
    fi
}

#
# Convert image and setup all requirements for qemu
#
function qemu::setup() {
    local input_file="${1}"
    shift
    local output_dir="${1}"
    shift

    local destination_image_file="$(image::filename "${output_dir}")"

    if [[ "${input_file}" =~ \.gz$ ]]; then
        if [[ ! -f "${input_file/.gz/}" ]]; then
            if ! image::decompress "${input_file}"; then
                log::error "Failed to decompress image ${input_file}"
                return 1
            fi
        fi

        input_file="${input_file/.gz/}"
    fi

    if ! cp "${input_file}" "${destination_image_file}"; then
        log::error "Failed to copy image ${input_file}"
        return 1
    fi

    if ! image::files_extract "${output_dir}"; then
        log::error "Failed to extract required files for qemu from ${destination_image_file}"
        return 1
    fi

    if ! image::driver_patch "${output_dir}"; then
        log::error "Failed to patch the pi driver file for qemu"
        return 1
    fi

    if ! image::convert "${output_dir}"; then
        log::error "Failed to convert image ${input_file}"
        return 1
    fi
}

export -f qemu::setup

#
# Run qemu with our image
#
function qemu::runner() {
    local workdir="${1}"
    shift
    local image_file="$(image::filename "${workdir}")"

    local -a cmdline_append=(
        "rw"
        "earlyprintk"
        "loglevel=8"
        "debug=y"
        "console=tty1"
        "console=ttyAMA1,115200"
        "root=/dev/mmcblk1p2"
        "rootfstype=ext4"
        "fsck.repair=yes"
        "rootwait"
        "rootdelay=1"
        "dwc_otg.lpm_enable=0"
        "usb-storage.quirks=174c:55aa:u"

        #dwc_otg.fiq_enable=1 dwc_otg.fiq_fsm_enable=0
        #"dwc_otg.lpm_enable=0"
        #"modules-load=dwc2,g_ether"

        #"coherent_pool=1M"
        #"8250.nr_uarts=0"
        #"snd_bcm2835.enable_headphones=1"
        #"snd_bcm2835.enable_hdmi=1"
        #"bcm2711_fb.fbwidth=1280"
        #"bcm2711_fb.fbheight=720"
        #"bcm2711_fb.fbdepth=32"
        #"bcm2711_fb.fbswap=1"
        #"vc_mem.mem_base=0x3f000000"
        #"vc_mem.mem_size=0x3f600000"
        #"net.ifnames=0"

        #"cgroup_memory=1"
        #"cgroup_enable=memory"
        #"apparmor=1"
        #"security=apparmor"
    )

    local -a command_line=(
        -d "unimp,guest_errors"
        -D /tmp/debug.log

        -machine raspi4b
        -cpu cortex-a72
        -dtb "${workdir}/${TARGET_QEMU_DRIVER}"

        -m 2G
        -smp 4

        -kernel "${workdir}/${TARGET_QEMU_KERNEL}"
        -initrd "${workdir}/${TARGET_QEMU_INITRD}"
        -append "${cmdline_append[*]}"
        -drive "id=card0,if=none,format=qcow2,index=0,file=${image_file}.qcow"

        -device "usb-net,netdev=net0,mac=02:ca:fe:f0:0d:01"
        -netdev "user,id=net0,hostfwd=tcp::2222-:22"
        #-chardev "pty,id=char0,logfile=/tmp/qemu-serial.log,signal=off"

        -device "sd-card,drive=card0"

        -usb
        -device usb-kbd
        -device usb-mouse

        #-serial chardev:char0
        -serial mon:stdio
        -serial pty
        -echr 8
    )

    qemu-system-aarch64 "${command_line[@]}"
}

################################################################################
# EOF                                                                          #
################################################################################
