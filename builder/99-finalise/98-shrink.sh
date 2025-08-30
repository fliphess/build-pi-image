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

#
# Shrink the filesystem
#

function shrink::check_filesystem() {
    local loopback="${1}"
    shift

    set +e +u

    log::info "Checking filesystem"

    e2fsck -pf "${loopback}"
    (("${?}" < 4)) && return

    log::warning "Filesystem error detected!"
    log::info "Trying to recover corrupted filesystem"

    e2fsck -y "${loopback}"
    (("${?}" < 4)) && return

    log::info "Trying to recover corrupted filesystem - Phase 2"
    e2fsck -fy -b 32768 "${loopback}"
    (("${?}" < 4)) && return

    log::error "Filesystem recoveries failed. Giving up..."
    exit 9
}

function shrink::main() {
    export LANGUAGE=POSIX
    export LC_ALL=POSIX
    export LANG=POSIX

    if ! fallocate --dig-holes /build/image.img; then
        exit::error "Failed to make image sparse with fallocate"
    fi

    log::info "Gathering data"

    # shellcheck disable=SC2012
    beforesize="$(
        ls -lh /build/image.img |
            cut -d ' ' -f 5 ||
            true
    )"

    if ! parted_output="$(parted -ms /build/image.img unit B print)"; then
        exit::error "Possibly invalid image. Run 'parted /build/image.img unit B print' manually to investigate"
    fi

    partnum="$(
        tail -n 1 <<<"${parted_output}" |
            cut -d ':' -f 1 ||
            true
    )"

    partstart="$(
        tail -n 1 <<<"${parted_output}" |
            cut -d ':' -f 2 |
            tr -d B ||
            true
    )"

    parttype="$(
        parted -s /build/image.img unit B print |
            grep "${partstart}" |
            grep logical ||
            true
    )"

    if [[ -z "${parttype}" ]]; then
        parttype="primary"
    else
        parttype="logical"
    fi

    loopback="$(losetup -f --show -o "${partstart}" /build/image.img)"

    if ! tune2fs_output="$(tune2fs -l "${loopback}")"; then
        echo "${tune2fs_output}"

        exit::error "tune2fs failed. Unable to shrink this type of image"
    fi

    currentsize="$(
        grep '^Block count:' <<<"${tune2fs_output}" |
            tr -d ' ' |
            cut -d ':' -f 2 ||
            true
    )"

    blocksize="$(
        grep '^Block size:' <<<"${tune2fs_output}" |
            tr -d ' ' |
            cut -d ':' -f 2 ||
            true
    )"

    # Make sure filesystem is ok
    shrink::check_filesystem "${loopback}"

    if ! minsize="$(resize2fs -P "${loopback}")"; then
        exit::error "resize2fs failed (1)"
    fi

    minsize="$(
        cut -d ':' -f 2 <<<"${minsize}" |
            tr -d ' ' ||
            true
    )"

    if [[ "${currentsize}" -eq "${minsize}" ]]; then
        log::info "Filesystem already shrunk to smallest size. Skipping filesystem shrinking"
    else
        # Add some free space to the end of the filesystem
        extra_space=$((currentsize - minsize))

        for space in 5000 1000 100; do
            if [[ "${extra_space}" -gt "${space}" ]]; then
                minsize=$((minsize + space))
                break
            fi
        done

        log::info "Shrinking filesystem"

        if ! resize2fs -p "${loopback}" "${minsize}"; then
            exit::error "resize2fs failed (2)"
        fi

        log::info "Zeroing any free space left"

        zerofree "${loopback}"

        sleep 1

        log::info "Shrinking partition"

        partnewsize="$((minsize * blocksize))"
        newpartend="$((partstart + partnewsize))"

        if ! parted -s -a minimal /build/image.img rm "${partnum}"; then
            exit::error "ERROR: parted failed (1)"
        fi

        if ! parted -s /build/image.img unit B mkpart "${parttype}" "${partstart}" "${newpartend}"; then
            exit::error "ERROR: parted failed (2)"
        fi

        log::info "Truncating image"

        if ! endresult="$(parted -ms /build/image.img unit B print free)"; then
            exit::error "ERROR: parted failed (3)"
        fi

        endresult="$(
            tail -1 <<<"${endresult}" |
                cut -d ':' -f 2 |
                tr -d 'B' ||
                true
        )"

        if ! truncate -s "${endresult}" /build/image.img; then
            exit::error "truncate failed"
        fi
    fi

    # shellcheck disable=SC2012
    aftersize="$(
        ls -lh /build/image.img |
            cut -d ' ' -f 5 ||
            true
    )"

    log::info "Shrunk /build/image.img from ${beforesize} to ${aftersize}"
}

shrink::main "${@}"
