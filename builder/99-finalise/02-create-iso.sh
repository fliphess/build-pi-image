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

# Set the destination image
declare image_file=/build/image.img

################################################################################
# Create the image rootfs mount                                                #
################################################################################

log::debug "Remove leftovers and create new  image directory"

rm -rf /build/image
mkdir -p /build/image

################################################################################
# If mounted: Unmount the leftover image file                                  #
################################################################################

log::debug "Unmount image file is mounted"

builder::unmount_image "${image_file}"

################################################################################
# Calculate sizes for root FS                                                  #
################################################################################

log::debug "Calculate sizes for root FS"

BOOT_SIZE="$((512 * 1024 * 1024))"
ROOT_SIZE=$(
    du \
        -x \
        --apparent-size \
        -s /build/rootfs \
        --exclude var/cache/apt/archives \
        --exclude boot/firmware \
        --block-size=1 |
        cut -f 1
)

################################################################################
# All partition sizes and starts will be aligned to this size                  #
################################################################################

ALIGN="$((8 * 1024 * 1024))"

################################################################################
# Add this much space to the calculated file size. This allows for             #
# some overhead (since actual space usage is usually rounded up to the         #
# filesystem block size) and gives some free space on the resulting            #
# image.                                                                       #
################################################################################

log::info "Partition our image file"

ROOT_MARGIN="$(echo "(${ROOT_SIZE} * 0.2 + 200 * 1024 * 1024) / 1" | bc)"

BOOT_PART_START=$((ALIGN))
BOOT_PART_SIZE=$(((BOOT_SIZE + ALIGN - 1) / ALIGN * ALIGN))
ROOT_PART_START=$((BOOT_PART_START + BOOT_PART_SIZE))
ROOT_PART_SIZE=$(((ROOT_SIZE + ROOT_MARGIN + ALIGN - 1) / ALIGN * ALIGN))
TARGET_IMAGE_SIZE=$((BOOT_PART_START + BOOT_PART_SIZE + ROOT_PART_SIZE))

truncate -s "${TARGET_IMAGE_SIZE}" "${image_file}"
parted --script "${image_file}" mklabel msdos
parted --script "${image_file}" unit B mkpart primary fat32 "${BOOT_PART_START}" "$((BOOT_PART_START + BOOT_PART_SIZE - 1))"
parted --script "${image_file}" unit B mkpart primary ext4 "${ROOT_PART_START}" "$((ROOT_PART_START + ROOT_PART_SIZE - 1))"

################################################################################
# Create loop device                                                           #
################################################################################

log::debug "Creating loop device..."

cnt=0

until builder::ensure_next_loopdev && LOOP_DEV="$(losetup --show --find --partscan "${image_file}")"; do
    if [[ "${cnt}" -lt 5 ]]; then
        cnt="$((cnt + 1))"
        echo "Error in losetup.  Retrying..."
        sleep 5
    else
        echo "ERROR: losetup failed; exiting"
        exit 1
    fi
done

builder::ensure_loopdev_partitions "${LOOP_DEV}"

################################################################################
# Create a filesystem inside the image loop device                             #
################################################################################

log::debug "Creating a filesystem inside our image loop device"

BOOT_DEV="${LOOP_DEV}p1"
ROOT_DEV="${LOOP_DEV}p2"
ROOT_FEATURES="^huge_file"

if grep -q 64bit /etc/mke2fs.conf; then
    ROOT_FEATURES="^64bit,${ROOT_FEATURES}"
fi

if [[ "${BOOT_SIZE}" -lt 134742016 ]]; then
    FAT_SIZE=16
else
    FAT_SIZE=32
fi

mkdosfs -n bootfs -F "${FAT_SIZE}" -s 4 -v "${BOOT_DEV}" >/dev/null
mkfs.ext4 -L rootfs -O "${ROOT_FEATURES}" "${ROOT_DEV}" >/dev/null

################################################################################
# Mount root filesystem on dir                                                 #
################################################################################

log::debug "Mount root filesystem on /build/image"

mount -v "${ROOT_DEV}" /build/image -t ext4

################################################################################
# Create boot filesystem directory in mounted root filesystem                  #
################################################################################

log::debug "Create /boot/firmware directory inside mounted root filesyste"

mkdir -p /build/image/boot/firmware

################################################################################
# Mount /boot/firmware filesystem in mounted root filesystem                   #
################################################################################

log::debug "Mount /boot/firmware filesystem in root filesystem"

mount -v "${BOOT_DEV}" /build/image/boot/firmware -t vfat

################################################################################
# Copy our chrooted rootfs inside our loopback device                          #
################################################################################

log::debug "Copy our chrooted rootfs inside our loopback device"

rsync -aHAXx --exclude /var/cache/apt/archives --exclude /boot/firmware /build/rootfs/ /build/image/
rsync -rtx /build/rootfs/boot/firmware/ /build/image/boot/firmware/

################################################################################
#                                                                              #
################################################################################
