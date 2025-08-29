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

log::debug "Generating SBOM file"

syft scan dir:"/build/image" \
    --base-path=/build/image \
    --source-name=/build/image.img \
    --source-version="${timestamp}" \
    -o spdx-json=/build/image.sbom

################################################################################
# Create INFO                                                                  #
################################################################################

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

log::debug "Reattaching loop device for shrinking"

if ! LOOP_DEV="$(builder::create_loopdev /build/image.img)"; then
    exit::error "Failed to create loopdev from /build/image.img"
fi

# Set the device partitions
ROOT_DEV="${LOOP_DEV}p2"
DATA_DEV="${LOOP_DEV}p3"

################################################################################
# Shrink                                                                       #
################################################################################

declare MAX_ATTEMPTS=10
declare ATTEMPT=0
declare PARTITIONS_EXIST=false

while [[ "${ATTEMPT}" -lt "${MAX_ATTEMPTS}" ]]; do
    log::debug "Checking if partition devices exist (attempt ${ATTEMPT})"

    if [[ -b "${LOOP_DEV}p1" ]] &&
        [[ -b "${LOOP_DEV}p2" ]] &&
        [[ -b "${LOOP_DEV}p3" ]]; then
        PARTITIONS_EXIST=true
        break
    fi

    ((ATTEMPT++))

    sleep 1
done

if [[ "${PARTITIONS_EXIST}" == false ]]; then
    log::error "Partition devices ${LOOP_DEV}p1, ${LOOP_DEV}p2, or ${LOOP_DEV}p3 do not exist after ${MAX_ATTEMPTS} attempts"
    exit 1
fi

################################################################################
# Shrink Root                                                                  #
################################################################################

log::debug "Shrinking root partition"

e2fsck -f "${ROOT_DEV}"
resize2fs -M "${ROOT_DEV}"

ROOT_PART_SIZE_NEW="$(resize2fs -P "${ROOT_DEV}" 2>/dev/null | awk '{print $NF}')"
ROOT_PART_SIZE_NEW="$((ROOT_PART_SIZE_NEW * 4096))"

################################################################################
# Shrink /data                                                                 #
################################################################################

log::debug "Shrinking data partition"

e2fsck -f "${DATA_DEV}"
resize2fs -M "${DATA_DEV}"

DATA_PART_SIZE_NEW="$(resize2fs -P "${DATA_DEV}" | awk '{print $NF}')"
DATA_PART_SIZE_NEW="$((DATA_PART_SIZE_NEW * 4096))"

################################################################################
# Detach the loop device
################################################################################

log::debug "Unmounting image file"
builder::unmount_image
losetup --detach-all

################################################################################
# Truncate the image (adjust BOOT_PART_START as needed)                        #
################################################################################

log::debug "Truncating image file to remove trailing zeros"

# A gap to shrink the rootfs
GAP_SIZE="$((3 * 1024 * 1024 * 1024))"

# Calculate partition sizes in sectors
BOOT_PART_START=$((8 * 1024 * 1024 / 512))      # 8MB start
BOOT_PART_SIZE=$((512 * 1024 * 1024 / 512))     # 512MB
ROOT_PART_SIZE_NEW=$((ROOT_PART_SIZE_NEW / 512))
DATA_PART_SIZE_NEW=$((DATA_PART_SIZE_NEW / 512))
GAP_SIZE=$((3 * 1024 * 1024 * 1024 / 512))      # 3GB gap

BOOT_PART_END=$((BOOT_PART_START + BOOT_PART_SIZE - 1))
ROOT_PART_START=$((BOOT_PART_END + 1))
ROOT_PART_END=$((ROOT_PART_START + ROOT_PART_SIZE_NEW - 1))
DATA_PART_START=$((ROOT_PART_END + GAP_SIZE + 1))
DATA_PART_END=$((DATA_PART_START + DATA_PART_SIZE_NEW - 1))

# Truncate image to correct size in bytes
truncate -s $(((DATA_PART_END + 1) * 512)) /build/image.img

# Resize partitions using sector numbers
parted -s /build/image.img resizepart 2 "${ROOT_PART_END}s"
parted -s /build/image.img resizepart 3 "${DATA_PART_END}s"

################################################################################
# Fix the partition sizes                                                      #
################################################################################

log::debug "Fixing partition alignment after truncation"

parted -s /build/image.img resizepart 2 "$((ROOT_PART_END / 512))s"
parted -s /build/image.img resizepart 3 "$((DATA_PART_END / 512))s"


################################################################################
# Reattach the loop device for verification (fschk)                            #
################################################################################

log::debug "Reattaching loop device for verification"

if ! LOOP_DEV="$(builder::create_loopdev /build/image.img)"; then
    exit::error "Failed to create loopdev from /build/image.img"
fi

e2fsck -f "${LOOP_DEV}p2"
e2fsck -f "${LOOP_DEV}p3"

################################################################################
# Detach the loop device                                                       #
################################################################################

log::debug "Detaching loop device after verification"

builder::unmount_image
losetup --detach-all

################################################################################
# Create bmap file                                                             #
################################################################################

if hash bmaptool 2>/dev/null; then
    log::debug "Creating BMAP file"

    bmaptool create -o /build/image.bmap /build/image.img
fi

################################################################################
#                                                                              #
################################################################################
