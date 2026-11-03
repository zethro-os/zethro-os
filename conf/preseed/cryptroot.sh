#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The encrypted root of the custom partitioning entries (03-installer IN-18; STANDARD LG-02),
# copied by custom.sh as check.d/04zethro_cryptroot: after the summary was accepted and before
# partman writes the rest, the partition for encryption that prepare.sh readied is set up as
# `Configure encrypted volumes` does (partman-crypto 134, `crypto_setup`: the table is
# committed, the passphrase asked before and seen is taken, the volume opened, partman scans
# again), and / is put on the open volume as the recipe puts it on a partition: ext4,
# formatted, mounted on /. Nothing was written before (decision of the project owner, D10.17).
# Not `set -u`: partman's shell libraries read variables they may not have set.
# shellcheck source=/dev/null # partman's library, not on the build machine
. /lib/partman/lib/crypto-base.sh
# The partitions of the unit in the current directory that are not free space.
used() {
	open_dialog PARTITIONS
	# shellcheck disable=SC2034,SC2154 # read_line, partman's, sets each field
	while { read_line num id size type fs path name; [ "$id" ]; }; do
		[ "$fs" = free ] || echo "$id"
	done
	close_dialog
}
pending=no
for dev in "$DEVICES"/*; do
	[ -d "$dev" ] || continue
	cd "$dev" || continue
	for id in $(used); do
		[ "$(cat "$id/method" 2>/dev/null)" = crypto ] && [ ! -f "$id/crypt_active" ] &&
			pending=yes
	done
done
[ "$pending" = yes ] || exit 0
crypto_check_setup || exit 1
crypto_setup no || exit 1
for dev in "$DEVICES"/*; do
	[ -f "$dev/crypt_realdev" ] || continue
	cd "$dev" || continue
	for id in $(used); do
		rm -f "$id/acting_filesystem" "$id/filesystem" "$id/format" "$id/formatable" \
			"$id/use_filesystem"
		echo format >"$id/method"
		echo ext4 >"$id/filesystem"
		echo ext4 >"$id/acting_filesystem"
		echo / >"$id/mountpoint"
		: >"$id/format"
		: >"$id/use_filesystem"
	done
done
exit 0
