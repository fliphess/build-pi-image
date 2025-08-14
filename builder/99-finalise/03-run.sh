#!/usr/bin/env bash
# shellcheck disable=SC2155
#
# The final stage in the image builder routine:
# - Cleanup and finalize the image.
# - Remove all the leftover files.
# - Generate metadata files
# - Compress the image
set -e -u -o pipefail

# Enable debug mode when given
if [[ "${*}" =~ --debug ]]; then
    set -x
fi

# shellcheck source=/dev/null
source library.sh || exit 1

# shellcheck source=/dev/null
source /config || exit 1

# Get a timestamp for the image output
declare timestamp="$(date +%Y-%m-%d-%H%M%S)"

# Set the destination image file
declare image_file=/build/image.img

# Set the output files
if [[ "${*}" =~ --qemu ]]; then
    log::debug "QEMU is enabled, appending -qemu to image filename"

    declare deploy_name="debian-raspberry-pi-${TARGET_RELEASE}-${TARGET_ARCH}-pi-builder-${timestamp}-qemu.img.gz"
else
    declare deploy_name="debian-raspberry-pi-${TARGET_RELEASE}-${TARGET_ARCH}-pi-builder-${timestamp}.img.gz"
fi

# Set more output artifacts
declare deploy_image_file="/deploy/${deploy_name}"
declare deploy_image_info="/deploy/${deploy_name/.gz/.info}"
declare deploy_image_sbom="/deploy/${deploy_name/.gz/.sbom.xz}"
declare deploy_image_bmap="/deploy/${deploy_name/.gz/.bmap}"

#
# Placeholders for global variables
#
declare TARGET_ARCH="${TARGET_ARCH:-}"
declare TARGET_RELEASE="${TARGET_RELEASE:-}"
declare TARGET_USER_NAME="${TARGET_USER_NAME:-}"

#
# Re-enable initramfs updates
#
if [[ -f /build/image/etc/initramfs-tools/update-initramfs.conf ]]; then
    sed -i 's/^update_initramfs=.*/update_initramfs=yes/' /build/image/etc/initramfs-tools/update-initramfs.conf
    sed -i 's/^MODULES=.*/MODULES=most/' /build/image/etc/initramfs-tools/initramfs.conf
    sed -i 's/^BUSYBOX=.*/BUSYBOX=y/' /build/image/etc/initramfs-tools/initramfs.conf
fi

#
# Rebuild initramfs
#
log::debug "Updating initramfs"

builder::on_chroot /build/image <<EOF
update-initramfs -k all -c

if [ -x /etc/init.d/fake-hwclock ]; then
    /etc/init.d/fake-hwclock stop
fi

if hash hardlink 2>/dev/null; then
    hardlink -t /usr/share/doc
fi
EOF

if [[ -d "/build/image/home/${TARGET_USER_NAME}/.config" ]]; then
    chmod 700 "/build/image/home/${TARGET_USER_NAME}/.config"
fi

rm -f /build/image/usr/bin/qemu-arm-static

if [[ ! "${*}" =~ --qemu ]]; then
    if [[ -e /build/image/etc/ld.so.preload.disabled ]]; then
        mv /build/image/etc/ld.so.preload.disabled /build/image/etc/ld.so.preload
    fi
fi

#
# Remove leftover files
#
declare -a remove_files_and_directories=(
    /etc/network/interfaces.dpkg-old
    /etc/apt/sources.list~
    /etc/apt/trusted.gpg~
    /etc/passwd-
    /etc/group-
    /etc/shadow-
    /etc/gshadow-
    /etc/subuid-
    /etc/subgid-
    /var/cache/debconf/*-old
    /var/lib/dpkg/*-old
    /usr/share/icons/*/icon-theme.cache
    /var/lib/dbus/machine-id
    /root/.vnc/private.key
    /etc/vnc/updateid
)

for filename in "${remove_files_and_directories[@]}"; do
    rm -rf "/build/image/${filename}"
done

true >/build/image/etc/machine-id
ln -nsf /proc/mounts /build/image/etc/mtab

find /build/image/var/log/ -type f -exec cp /dev/null {} \;

#
# Create /etc/rpi-issue
#
log::debug "Generating /etc/rpi-issue"

builder::update_issue /build/image
install -m 644 /build/image/etc/rpi-issue /build/image/boot/firmware/issue.txt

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

if hash syft 2>/dev/null; then
    log::debug "Generating SBOM file"

    syft scan dir:"/build/image" \
        --base-path="/build/image" \
        --source-name="${image_file}" \
        --source-version="${timestamp}" \
        -o spdx-json=/build/image.sbom
fi

ROOT_DEV="$(awk "\$2 == \"/build/image\" {print \$1}" /etc/mtab)"

log::debug "Unmounting root filesystem"
builder::unmount /build/image

log::debug "Making root filesystem sparse"
zerofree "${ROOT_DEV}"

log::debug "Unmounting image file"
builder::unmount_image "${image_file}"

if hash bmaptool 2>/dev/null; then
    log::debug "Creating BMAP file"

    bmaptool create -o /build/image.bmap "${image_file}"
fi

#
# Compress the image file
#

log::debug "Compressing image file"

pigz \
    --force -6 \
    "${image_file}" \
    --stdout \
    >"${deploy_image_file}"

log::info "IMAGE file is: ${deploy_image_file}"

#
#  Copy SBOM in place
#

if [[ -f /build/image.sbom ]]; then
    xz -c /build/image.sbom >"${deploy_image_sbom}"

    log::info "SBOM file is: ${deploy_image_sbom}"
fi

#
# Copy BMAP file in place
#

if [[ -f /build/image.bmap ]]; then
    cp /build/image.bmap "${deploy_image_bmap}"

    log::info "BMAP file is: ${deploy_image_bmap}"
fi

#
# Copy info file in place
#

if [[ -f /build/image.info ]]; then
    cp /build/image.info "${deploy_image_info}"

    log::info "INFO file is: ${deploy_image_info}"
fi

log::info "All done!"
