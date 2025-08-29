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
# All partition sizes and starts will be aligned to this size                  #
################################################################################

# Align on 8mb
ALIGN="$((8 * 1024 * 1024))" # 8MB alignment

# A gap to shrink the rootfs
GAP_SIZE="$((3 * 1024 * 1024 * 1024))"

################################################################################
# Calculate sizes for filesystems                                              #
################################################################################

# The size of the boot partition
BOOT_SIZE="$((512 * 1024 * 1024))" # 512MB for /boot

# The size of the root partition
ROOT_SIZE="$(
    du \
        -x \
        --apparent-size \
        -s /build/rootfs \
        --exclude var/cache/apt/archives \
        --exclude boot/firmware \
        --exclude data/ \
        --block-size=1 |
        cut -f 1
)"

# The size of the data partition
DATA_SIZE="$(
    du \
        -x \
        --apparent-size \
        -s /build/rootfs/data \
        --block-size=1 |
        cut -f 1
)"

# Add margins for root and data partitions
ROOT_MARGIN="$(echo "(${ROOT_SIZE} * 0.3 + 500 * 1024 * 1024) / 1" | bc)"
DATA_MARGIN="$(echo "(${DATA_SIZE} * 0.3 + 500 * 1024 * 1024) / 1" | bc)"

# Align and round up partition sizes
ROOT_PART_SIZE="$(((ROOT_SIZE + ROOT_MARGIN + ALIGN - 1) / ALIGN * ALIGN))"
DATA_PART_SIZE="$(((DATA_SIZE + DATA_MARGIN + ALIGN - 1) / ALIGN * ALIGN))"

# Calculate partition start/end sectors
BOOT_PART_START="$((ALIGN / 512))" # 8 MB start (sector 16384)
BOOT_PART_END="$((BOOT_PART_START + BOOT_SIZE / 512 - 1))"

ROOT_PART_START="$((BOOT_PART_END + 1))"
ROOT_PART_END="$((ROOT_PART_START + ROOT_PART_SIZE / 512 - 1))"

DATA_PART_START="$((ROOT_PART_END + GAP_SIZE / 512 + 1))"
DATA_PART_END="$((DATA_PART_START + DATA_PART_SIZE / 512 - 1))"

# Total image size (aligned to 8 MB)
TARGET_IMAGE_SIZE="$(((DATA_PART_END + ALIGN / 512) * 512))"

# Create sparse image file
truncate -s "${TARGET_IMAGE_SIZE}" "${image_file}"

log::debug "Partition our image file"

parted --script "${image_file}" mklabel msdos
parted --script "${image_file}" unit B mkpart primary fat32 "${BOOT_PART_START}s" "${BOOT_PART_END}s"
parted --script "${image_file}" unit B mkpart primary ext4 "${ROOT_PART_START}s" "${ROOT_PART_END}s"
parted --script "${image_file}" unit B mkpart primary ext4 "${DATA_PART_START}s" "${DATA_PART_END}s"

################################################################################
# Create loop device                                                           #
################################################################################

log::debug "Creating loop device..."

if ! LOOP_DEV="$(builder::create_loopdev "${image_file}")"; then
    exit::error "Failed to create loopdev from ${image_file}"
fi

################################################################################
# Create a filesystem inside the image loop device                             #
################################################################################

log::debug "Creating a filesystem inside our image loop device"

BOOT_DEV="${LOOP_DEV}p1"
ROOT_DEV="${LOOP_DEV}p2"
DATA_DEV="${LOOP_DEV}p3"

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
mkfs.ext4 -L datafs -O "${ROOT_FEATURES}" "${DATA_DEV}" >/dev/null

################################################################################
# Mount root filesystem on dir                                                 #
################################################################################

log::debug "Mount root filesystem on /build/image"

mount -v "${ROOT_DEV}" /build/image -t ext4

################################################################################
# Create boot filesystem directory in mounted root filesystem                  #
################################################################################

log::debug "Create /boot/firmware directory inside mounted root filesystem"

mkdir -p /build/image/boot/firmware

################################################################################
# Mount /boot/firmware filesystem in mounted root filesystem                   #
################################################################################

log::debug "Mount /boot/firmware filesystem in root filesystem"

mount -v "${BOOT_DEV}" /build/image/boot/firmware -t vfat

################################################################################
# Create data filesystem directory in mounted root filesystem                  #
################################################################################

log::debug "Create /data directory inside mounted root filesystem"

mkdir -p /build/image/data

################################################################################
# Mount /boot/firmware filesystem in mounted root filesystem                   #
################################################################################

log::debug "Mount /data filesystem in root filesystem"

mount -v "${DATA_DEV}" /build/image/data -t ext4

################################################################################
# Copy our chrooted rootfs inside our loopback device                          #
################################################################################

log::debug "Copy our chrooted rootfs inside our loopback device"

rsync -aHAXx --exclude /var/cache/apt/archives --exclude /boot/firmware /build/rootfs/ /build/image/
rsync -rtx /build/rootfs/boot/firmware/ /build/image/boot/firmware/

################################################################################
#                                                                              #
################################################################################
