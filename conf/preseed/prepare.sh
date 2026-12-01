#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 03-installer IN-18 (STANDARD LG-02), copied by custom.sh as display.d/15zethro_prepare:
# before each showing of the menu, the partition for encryption of the guided recipe made
# ready as partman-auto-crypto readies its own (dm-crypt, `crypto_prepare_method` of
# partman-crypto 134, not erased first, as partman-auto-crypto/erase_disks false says). One
# made by hand has its crypto_type from partman-crypto, and is left alone. An EFI system
# partition that is not being made is dropped from partman's claim (init.d/50efi), which would
# mount the first on /boot/efi: nothing existing is reused (IN-18).
# Not `set -u`: partman's shell libraries read variables they may not have set.
# shellcheck source=/dev/null # partman's library, not on the build machine
. /lib/partman/lib/base.sh
# shellcheck source=/dev/null # partman's library, not on the build machine
. /lib/partman/lib/crypto-base.sh
for dev in "$DEVICES"/*; do
	[ -d "$dev" ] || continue
	cd "$dev" || continue
	ids=
	open_dialog PARTITIONS
	# shellcheck disable=SC2034,SC2154 # read_line, partman's, sets each field
	while { read_line num id size type fs path name; [ "$id" ]; }; do
		[ "$fs" = free ] || ids="$ids $id"
	done
	close_dialog
	for id in $ids; do
		if [ "$(cat "$id/method" 2>/dev/null)" = efi ] && [ ! -f "$id/format" ]; then
			rm -f "$id/method"
		fi
		[ "$(cat "$id/method" 2>/dev/null)" = crypto ] || continue
		[ ! -f "$id/crypto_type" ] || continue
		echo dm-crypt >"$id/crypto_type"
		crypto_prepare_method "$dev/$id" dm-crypt || exit 1
		touch "$id/skip_erase"
	done
done
exit 0
