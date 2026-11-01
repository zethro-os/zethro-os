#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The custom partitioning entries of 03-installer IN-18 (STANDARD LG-02), run by encrypt.sh
# with the answer of question 4: the method regular on the first unit, which disk.sh set,
# with the recipe of the firmware and of that answer; prepare.sh as a display.d hook, which
# readies the recipe's partition for encryption; cryptboot.sh before partman-crypto's
# `Configure encrypted volumes` (Debian's kept beside as do_option.debian) and as a check.d
# hook, which refuse a partition for encryption without /boot; then partman's menu, once.
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
[ -d /sys/firmware/efi ] && firmware=uefi || firmware=bios
[ "${1:-}" = true ] && kind=crypto || kind=plain
db_set partman-auto/method regular
db_set partman-auto/expert_recipe_file "/cdrom/preseed/partman-$firmware-custom-$kind.recipe"
cp /cdrom/preseed/prepare.sh /lib/partman/display.d/15zethro_prepare
chmod 0755 /lib/partman/display.d/15zethro_prepare
crypto=/lib/partman/choose_partition/35crypto
mv "$crypto/do_option" "$crypto/do_option.debian"
cp /cdrom/preseed/cryptboot.sh "$crypto/do_option"
chmod 0755 "$crypto/do_option"
cp /cdrom/preseed/cryptboot.sh /lib/partman/check.d/06zethro_boot
chmod 0755 /lib/partman/check.d/06zethro_boot
db_fset partman/choose_partition seen false
