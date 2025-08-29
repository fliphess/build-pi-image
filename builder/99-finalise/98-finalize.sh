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

################################################################################
# Get a timestamp for the image output                                         #
################################################################################

log::debug "Retrieve timestamp for image file"

declare timestamp="$(</build/rootfs/etc/build-time)"

################################################################################
# Create SBOM                                                                  #
################################################################################

if [[ ! "${*}" =~ --debug ]]; then
    log::debug "Generating SBOM file"

    syft scan dir:"/build/image" \
        --base-path=/build/image \
        --source-name=/build/image.img \
        --source-version="${timestamp}" \
        -o spdx-json=/build/image.sbom
fi

################################################################################
# Create INFO                                                                  #
################################################################################

if [[ ! "${*}" =~ --debug ]]; then
    log::debug "Generating INFO file"

    cp /build/image/etc/rpi-issue /build/image.info

    {
        if [[ -f /build/image/usr/share/doc/raspberrypi-kernel/changelog.Debian.gz ]]; then

            firmware="$(
                zgrep "firmware as of" /build/image/usr/share/doc/raspberrypi-kernel/changelog.Debian.gz |
                    head -n1 |
                    sed -n 's|.* \([^ ]*\)$|\1|p'
            )"

            kernel="$(curl -s -L "https://github.com/raspberrypi/firmware/raw/${firmware}/extra/git_hash")"
            uname="$(curl -s -L "https://github.com/raspberrypi/firmware/raw/${firmware}/extra/uname_string7")"

            printf "\n\nFirmware: https://github.com/raspberrypi/firmware/tree/%s\n" "${firmware}"
            printf "Kernel: https://github.com/raspberrypi/linux/tree/%s\n" "${kernel}"
            printf "Uname string: %s\n" "${uname}"
        fi

        printf "\nPackages:\n"
        dpkg -l --root /build/image

    } >>/build/image.info
fi

################################################################################
# Get root dev                                                                 #
################################################################################

ROOT_DEV="$(findmnt -n -o SOURCE --target /build/image)"
DATA_DEV="$(findmnt -n -o SOURCE --target /build/image/data)"

################################################################################
# Unmount root filesystem                                                      #
################################################################################

log::debug "Unmounting filesystems"

builder::unmount /build/image

################################################################################
# Make root filesystem sparse: Remove trailing zero's                          #
################################################################################

log::debug "Making image root filesystem sparse: Remove trailing zero's"

zerofree "${ROOT_DEV}"
zerofree "${DATA_DEV}"

################################################################################
# Ummount image file                                                           #
################################################################################

log::debug "Unmounting image file"

builder::unmount_image
losetup --detach-all

################################################################################
# Reattach image to loopback device                                            #
################################################################################

GAP_SIZE=$((3 * 1024 * 1024 * 1024))   # 3GB
GAP_SECTORS=$(( GAP_SIZE / 512 ))      # = 6291456

BOOT_PART_SIZE=$((256 * 1024 * 1024))  # 256MB
BOOT_PART_SIZE_SECTORS=$(( BOOT_PART_SIZE / 512 ))  # = 524288
BOOT_PART_START_SECTORS=$(( (8 * 1024 * 1024) / 512 ))  # 8MB / 512 = 16384

ROOT_PART_SIZE_BYTES=$(( 2 * 1024 * 1024 * 1024 ))   # 2 GiB
ROOT_PART_SIZE_SECTORS=$(( ROOT_PART_SIZE_BYTES / 512 ))

DATA_PART_SIZE_SECTORS=$(
  parted -s /build/image.img unit s print 2>/dev/null |
  awk '/^[[:space:]]*3[[:space:]]/ {
    start=$2; end=$3;
    gsub(/s/,"",start); gsub(/s/,"",end);
    print (end - start + 1);
    exit
  }'
)


log::debug "Reattaching loop device for shrinking"

# Probe minimal filesystem sizes once, ensure final targets are not smaller,
# shrink filesystems exactly to final sizes, run parted/truncate, then verify.

# Reattach image for probing
LOOP_DEV="$(builder::get_ready_loopdev)"
ROOT_DEV="${LOOP_DEV}p2"
DATA_DEV="${LOOP_DEV}p3"

# Ensure filesystems are consistent and get minimal sizes (blocks) and block sizes
builder::fsck_and_resize_partition 2

LOOP_DEV="$(builder::get_ready_loopdev)"
bsize_root="$(dumpe2fs -h "${LOOP_DEV}p2" 2>/dev/null | awk -F': *' '/Block size/ {print $2; exit}')" || bsize_root=4096
bsize_root="${bsize_root:-4096}"
root_min_blocks="$(resize2fs -P "${LOOP_DEV}p2" 2>/dev/null | awk '{print $NF}')" || root_min_blocks=0
ROOT_MIN_BYTES=$(( root_min_blocks * bsize_root ))

builder::fsck_and_resize_partition 3

LOOP_DEV="$(builder::get_ready_loopdev)"
bsize_data="$(dumpe2fs -h "${LOOP_DEV}p3" 2>/dev/null | awk -F': *' '/Block size/ {print $2; exit}')" || bsize_data=4096
bsize_data="${bsize_data:-4096}"
data_min_blocks="$(resize2fs -P "${LOOP_DEV}p3" 2>/dev/null | awk '{print $NF}')" || data_min_blocks=0
DATA_MIN_BYTES=$(( data_min_blocks * bsize_data ))

# Compute final targets from sector sizes (already computed above)
ROOT_TARGET_BYTES=$(( ROOT_PART_SIZE_SECTORS * 512 ))
DATA_TARGET_BYTES=$(( DATA_PART_SIZE_SECTORS * 512 ))

# Ensure final targets are not smaller than the minimal filesystem sizes
if (( ROOT_TARGET_BYTES < ROOT_MIN_BYTES )); then
    log::warning "Requested root target (${ROOT_TARGET_BYTES}) < root minimal size (${ROOT_MIN_BYTES}), using minimal size"
    ROOT_TARGET_BYTES=${ROOT_MIN_BYTES}
    ROOT_PART_SIZE_SECTORS=$(((ROOT_TARGET_BYTES + 511) / 512))
fi

if (( DATA_TARGET_BYTES < DATA_MIN_BYTES )); then
    log::warning "Requested data target (${DATA_TARGET_BYTES}) < data minimal size (${DATA_MIN_BYTES}), using minimal size"
    DATA_TARGET_BYTES=${DATA_MIN_BYTES}
    DATA_PART_SIZE_SECTORS=$(((DATA_TARGET_BYTES + 511) / 512))
fi

# Force shrink to exact final size (one-block slack handled inside function)
builder::fsck_and_resize_partition 2 "${ROOT_TARGET_BYTES}"
builder::fsck_and_resize_partition 3 "${DATA_TARGET_BYTES}"

# compute partition boundaries (sectors)
BOOT_PART_END=$((BOOT_PART_START_SECTORS + BOOT_PART_SIZE_SECTORS - 1))
ROOT_PART_START=$((BOOT_PART_END + 1))
ROOT_PART_END=$((ROOT_PART_START + ROOT_PART_SIZE_SECTORS - 1))

# Resize partition 2 (root) to the computed end
echo yes | parted -a optimal /build/image.img ---pretend-input-tty unit s resizepart 2 "${ROOT_PART_END}"

# Read current partition 3 start (sector) from the image and compute desired end
DATA_PART_START_CURRENT=$(
  parted -s /build/image.img unit s print 2>/dev/null |
  awk '/^[[:space:]]*3[[:space:]]/ { gsub(/s/,"",$2); print $2; exit }'
)

DESIRED_DATA_END=$(( DATA_PART_START_CURRENT + DATA_PART_SIZE_SECTORS - 1 ))

if (( DESIRED_DATA_END < DATA_PART_START_CURRENT )); then
    exit::error "Computed data end (${DESIRED_DATA_END}) is before start (${DATA_PART_START_CURRENT})"
fi

# Resize partition 3 (data) using actual start and computed desired end
echo yes | parted -a optimal /build/image.img ---pretend-input-tty unit s resizepart 3 "${DESIRED_DATA_END}"

DATA_PART_END="${DESIRED_DATA_END}"
TARGET_TRUNCATE_BYTES=$(((DATA_PART_END + 1) * 512))

log::debug "Truncating image file to remove trailing zeros"
truncate -s "${TARGET_TRUNCATE_BYTES}" /build/image.img

sync
losetup --detach-all 2>/dev/null || true
partprobe /build/image.img || true
udevadm settle 10 || true

# Final verification: reattach and run e2fsck once per partition. Fail hard if verification fails.
LOOP_DEV="$(builder::get_ready_loopdev)"
for p in 2 3; do
    part="${LOOP_DEV}p${p}"
    echo no | e2fsck -fy "${part}" || { log::error "e2fsck failed on ${part}"; builder::unmount_image; exit 1; }
done

# Clean up
builder::unmount_image
losetup --detach-all

# Create bmap file afterwards if not in debug mode
if [[ ! "${*}" =~ --debug ]]; then
    if hash bmaptool 2>/dev/null; then
        log::debug "Creating BMAP file"
        bmaptool create -o /build/image.bmap /build/image.img
    fi
fi
