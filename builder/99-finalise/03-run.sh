#!/usr/bin/env bash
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

#
# Placeholders for global variables
#
declare TARGET_USER_NAME="${TARGET_USER_NAME:-}"
declare TARGET_IMAGE_TIMESTAMP="${TARGET_IMAGE_TIMESTAMP:-}"
declare TARGET_IMAGE_FILENAME="${TARGET_IMAGE_FILENAME:-}"

#
# Set location to image file
#

if [[ "${*}" =~ --qemu ]]; then
    TARGET_IMAGE_FILENAME="${TARGET_IMAGE_FILENAME}-qemu"
    log::info "QEMU is enabled, using filename: ${TARGET_IMAGE_FILENAME}"
fi

declare TARGET_IMAGE_FILE="/build/${TARGET_IMAGE_FILENAME}.img"
declare TARGET_ARCHIVE_FILE="/deploy/${TARGET_IMAGE_FILENAME}.img.gz"

#
# Configure output artifacts
#
#

declare TARGET_IMAGE_INFO_FILE="/build/${TARGET_IMAGE_FILENAME}.info"
declare TARGET_IMAGE_SBOM_FILE="/build/${TARGET_IMAGE_FILENAME}.sbom"
declare TARGET_IMAGE_BMAP_FILE="/build/${TARGET_IMAGE_FILENAME}.bmap"

if [[ -f /build/image/etc/initramfs-tools/update-initramfs.conf ]]; then
    sed -i 's/^update_initramfs=.*/update_initramfs=yes/' /build/image/etc/initramfs-tools/update-initramfs.conf
    sed -i 's/^MODULES=.*/MODULES=most/' /build/image/etc/initramfs-tools/initramfs.conf
    sed -i 's/^BUSYBOX=.*/BUSYBOX=y/' /build/image/etc/initramfs-tools/initramfs.conf
fi

log::debug "Updating initramfs, stopping services"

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

rm -f /build/image/etc/network/interfaces.dpkg-old
rm -f /build/image/etc/apt/sources.list~
rm -f /build/image/etc/apt/trusted.gpg~
rm -f /build/image/etc/passwd-
rm -f /build/image/etc/group-
rm -f /build/image/etc/shadow-
rm -f /build/image/etc/gshadow-
rm -f /build/image/etc/subuid-
rm -f /build/image/etc/subgid-
rm -f /build/image/var/cache/debconf/*-old
rm -f /build/image/var/lib/dpkg/*-old
rm -f /build/image/usr/share/icons/*/icon-theme.cache
rm -f /build/image/var/lib/dbus/machine-id
rm -f /build/image/root/.vnc/private.key
rm -f /build/image/etc/vnc/updateid

true >/build/image/etc/machine-id

ln -nsf /proc/mounts /build/image/etc/mtab

find /build/image/var/log/ -type f -exec cp /dev/null {} \;

log::debug "Generating /etc/rpi-issue"

builder::update_issue /build/image
install -m 644 /build/image/etc/rpi-issue /build/image/boot/firmware/issue.txt

cp /build/image/etc/rpi-issue "${TARGET_IMAGE_INFO_FILE}"

{
    if [[ -f /build/image/usr/share/doc/raspberrypi-kernel/changelog.Debian.gz ]]; then

        firmware="$(
            zgrep "firmware as of" /build/image/usr/share/doc/raspberrypi-kernel/changelog.Debian.gz |
                head -n1 |
                sed -n 's|.* \([^ ]*\)$|\1|p'
        )"

        kernel="$(curl -s -L "https://github.com/raspberrypi/firmware/raw/${firmware}/extra/git_hash")"
        uname="$(curl -s -L "https://github.com/raspberrypi/firmware/raw/${firmware}/extra/uname_string7")"

        printf "\nFirmware: https://github.com/raspberrypi/firmware/tree/%s\n" "${firmware}"
        printf "Kernel: https://github.com/raspberrypi/linux/tree/%s\n" "${kernel}"
        printf "Uname string: %s\n" "${uname}"
    fi

    printf "\nPackages:\n"
    dpkg -l --root /build/image

} >>"${TARGET_IMAGE_INFO_FILE}"

if hash syft 2>/dev/null; then
    log::debug "Generating SBOM file"

    syft scan dir:"/build/image" \
        --base-path="/build/image" \
        --source-name="${TARGET_IMAGE_FILENAME}" \
        --source-version="${TARGET_IMAGE_TIMESTAMP}" \
        -o spdx-json="${TARGET_IMAGE_SBOM_FILE}"
fi

ROOT_DEV="$(awk "\$2 == \"/build/image\" {print \$1}" /etc/mtab)"

log::debug "Unmounting root filesystem"
builder::unmount /build/image

log::debug "Making root filesystem sparse"
zerofree "${ROOT_DEV}"

log::debug "Unmounting image file"
builder::unmount_image "${TARGET_IMAGE_FILE}"

if hash bmaptool 2>/dev/null; then
    log::debug "Creating BMAP file"

    bmaptool create -o "${TARGET_IMAGE_BMAP_FILE}" "${TARGET_IMAGE_FILE}"
fi

#
# Cleanup deploy dir
#

log::debug "Removing existing files with conflicting filenames"
mkdir -p /deploy

#
# Compress the image file
#

log::debug "Compressing image file"

pigz \
    --force -6 \
    "${TARGET_IMAGE_FILE}" \
    --stdout \
    >"${TARGET_ARCHIVE_FILE}"

if [[ -f "${TARGET_ARCHIVE_FILE}" ]]; then
    log::info "IMAGE file is: deploy/$(basename "${TARGET_ARCHIVE_FILE}")"
fi

#
#  Copy SBOM in place
#

if [[ -f "${TARGET_IMAGE_SBOM_FILE}" ]]; then
    xz -c "${TARGET_IMAGE_SBOM_FILE}" >"/deploy/$(basename "${TARGET_IMAGE_SBOM_FILE}").xz"

    log::info "SBOM file is: deploy/$(basename "${TARGET_IMAGE_SBOM_FILE}").xz"
fi

#
# Copy BMAP file in place
#

if [[ -f "${TARGET_IMAGE_BMAP_FILE}" ]]; then
    cp "${TARGET_IMAGE_BMAP_FILE}" /deploy/

    log::info "BMAP file is: deploy/$(basename "${TARGET_IMAGE_BMAP_FILE}")"
fi

#
# Copy info file in place
#

if [[ -f "${TARGET_IMAGE_INFO_FILE}" ]]; then
    cp "${TARGET_IMAGE_INFO_FILE}" /deploy/

    log::info "INFO file is: deploy/$(basename "${TARGET_IMAGE_INFO_FILE}")"
fi

log::info "All done!"
