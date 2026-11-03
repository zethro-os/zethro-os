#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The custom partitioning entries of 03-installer IN-18 (STANDARD LG-02), run by encrypt.sh
# with the answer of question 4, after questions.sh (which refused a unit with under 20 GB
# free and asked the passphrase): partman's own mode for the largest free space, never a
# whole unit. No method and no disk are set, so partman-auto's 10initial_auto asks its
# question, answered `biggest_free` (V, partman-auto 177: the whole-unit path, taken when
# a method and a disk are preseeded, makes a new label and reuses nothing), and runs the
# recipe of the firmware and of the answer of question 4 on the free space, with an EFI system
# partition of its own, never one that exists; prepare.sh as a display.d hook, which readies
# the partition for encryption; summary.sh as a check.d hook, the summary before the write;
# cryptroot.sh, after it, which opens the volume and puts / on it; cryptboot.sh before
# partman-crypto's `Configure encrypted volumes` (Debian's kept beside as do_option.debian)
# and as a check.d hook; then partman's menu, once.
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
[ -d /sys/firmware/efi ] && firmware=uefi || firmware=bios
[ "${1:-}" = true ] && kind=crypto || kind=plain
db_set partman-auto/init_automatically_partition biggest_free
db_fset partman-auto/init_automatically_partition seen true
# The encrypted layout has no swap (IN-18): partman's question about it is answered, no.
if [ "$kind" = crypto ]; then
	db_set partman-basicfilesystems/no_swap false
	db_fset partman-basicfilesystems/no_swap seen true
fi
db_set partman-auto/expert_recipe_file "/cdrom/preseed/partman-$firmware-custom-$kind.recipe"
cp /cdrom/preseed/prepare.sh /lib/partman/display.d/15zethro_prepare
chmod 0755 /lib/partman/display.d/15zethro_prepare
cp /cdrom/preseed/summary.sh /lib/partman/check.d/03zethro_summary
chmod 0755 /lib/partman/check.d/03zethro_summary
cp /cdrom/preseed/cryptroot.sh /lib/partman/check.d/04zethro_cryptroot
chmod 0755 /lib/partman/check.d/04zethro_cryptroot
crypto=/lib/partman/choose_partition/35crypto
mv "$crypto/do_option" "$crypto/do_option.debian"
cp /cdrom/preseed/cryptboot.sh "$crypto/do_option"
chmod 0755 "$crypto/do_option"
cp /cdrom/preseed/cryptboot.sh /lib/partman/check.d/06zethro_boot
chmod 0755 /lib/partman/check.d/06zethro_boot
# A test image's unattended entry (zethro/unattended=true, IN-06) takes the menu and the summary
# unasked: priority high would stop on them.
case " $(cat /proc/cmdline) " in
	*" zethro/unattended=true "*) : >/tmp/zethro-unattended ;;
	*) db_fset partman/choose_partition seen false ;;
esac
