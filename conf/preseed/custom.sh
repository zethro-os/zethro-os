#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The custom partitioning entries of 03-installer IN-18 (STANDARD LG-02), run by encrypt.sh
# with the answer of question 4, after questions.sh. The custom path is the partitioner, not a
# proposal (H-38): 10initial_auto's marker is set, so its question and proposal never run and
# partman opens on the disk as it is. The whole-unit choices leave `Guided partitioning`,
# which keeps the largest free space, running the recipe of the firmware and of the answer
# of question 4, and the by hand choice (V, partman-auto 177). Hooks: prepare.sh in
# display.d readies the recipe's partition for encryption; summary.sh in check.d, the
# summary before the write; cryptroot.sh after it, which opens the volume and puts / on it;
# cryptboot.sh before partman-crypto's `Configure encrypted volumes` (Debian's kept beside as
# do_option.debian) and in check.d; target.sh in finish.d, for the partitioner entered again
# after the base system (H-43). The entry's preseed answers nothing of partman (H-40).
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
[ -d /sys/firmware/efi ] && firmware=uefi || firmware=bios
[ "${1:-}" = true ] && kind=crypto || kind=plain
: >/var/lib/partman/initial_auto
choices=/lib/partman/automatically_partition
rm -rf "$choices/50some_device" "$choices/60some_device_lvm" "$choices/70some_device_crypto"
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
cp /cdrom/preseed/target.sh /lib/partman/finish.d/54zethro_target
chmod 0755 /lib/partman/finish.d/54zethro_target
