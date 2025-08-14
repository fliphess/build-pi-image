#!/usr/bin/env bash
# Set the timezone
#
# This pi-builder configuration script sets the timezone
# This is a base configuration setting that can be changed using cloud-init.
#
#set -e -u -o pipefail
#
## Enable debug mode when given
#if [[ "${*}" =~ --debug ]]; then
#    set -x
#fi
#
## shellcheck source=/dev/null
#source library.sh || exit 1
#
## shellcheck source=/dev/null
#source /config || exit 1
#
##
## Placeholder variables
##
#declare TARGET_TIMEZONE="${TARGET_TIMEZONE:-}"
#
##
## Configure the timezone
##
#log::debug "Configuring timezone settings"
#
#echo "${TARGET_TIMEZONE}" >/build/rootfs/etc/timezone
#rm /build/rootfs/etc/localtime
#
##
## Set the timezone in tzdata
##
#log::debug "Reconfigure tzdata"
#
#builder::on_chroot /build/rootfs <<EOF
#dpkg-reconfigure -f noninteractive tzdata
#EOF
