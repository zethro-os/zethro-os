#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 03-installer IN-23 (STANDARD LG-02), run by the late command after efiboot.sh: when the
# disk of /target/boot is not the first unit of zethro-di, the installer's last note says the
# firmware's boot order is to be set. Nothing when it is, or when either is not found.
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
part=$(awk '$2 == "/target/boot" { print $1 }' /proc/mounts)
[ -n "$part" ] || exit 0
disk=/dev/$(basename "$(readlink -f "/sys/class/block/${part##*/}/..")")
first=$(/tmp/zethro-di disks | sed -n 1p)
first=${first%%,*}
[ -n "$first" ] || exit 0
[ "$first" != "$disk" ] || exit 0
debconf-loadtemplate zethro /cdrom/preseed/zethro.templates
db_input critical zethro/firmware-order || true
db_go || true
exit 0
