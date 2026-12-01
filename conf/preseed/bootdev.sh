#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# GRUB's boot device on BIOS (03-installer IN-15; STANDARD LG-02): a partman finish hook,
# copied by encrypt.sh to /lib/partman/finish.d/30zethro_bootdev, run after partman has
# mounted the new system; sets grub-installer/bootdev to the disk of /target/boot, the disk of
# question 5, marked seen, so grub-installer asks no device question. Nothing on UEFI.
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
[ -d /sys/firmware/efi ] && exit 0
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
part=$(awk '$2 == "/target/boot" { print $1 }' /proc/mounts)
[ -n "$part" ] || exit 0
disk=$(basename "$(readlink -f "/sys/class/block/${part##*/}/..")")
case $disk in
	'' | *[!a-z0-9]*) exit 0 ;;
esac
[ -b "/dev/$disk" ] || exit 0
db_set grub-installer/bootdev "/dev/$disk"
db_fset grub-installer/bootdev seen true
exit 0
