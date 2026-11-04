#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The encrypted volume of the custom partitioning entries (03-installer IN-18; STANDARD LG-02),
# copied by custom.sh as check.d/04zethro_cryptroot: after the summary, before partman writes
# the rest, the partition for encryption that prepare.sh readied is set up as `crypto_setup`
# of partman-crypto 134 does (passphrase asked before), then becomes the physical volume of a
# volume group holding the recipe's `$lvmok{ }` lines, the 2 GiB swap and /, as
# autopartition-crypto and auto_lvm_perform do (decision of the project owner, D10.17).
# Not `set -u`: partman's shell libraries read variables they may not have set.
# shellcheck disable=SC1091,SC2086 # libraries absent here; $pvs is a word list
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
pvs=
for dev in "$DEVICES"/*; do
	[ -f "$dev/crypt_realdev" ] || continue
	cd "$dev" || continue
	for id in $(used); do
		rm -f "$id/acting_filesystem" "$id/filesystem" "$id/format" "$id/formatable" \
			"$id/use_filesystem"
		echo lvm >"$id/method"
	done
	pvs="$pvs $(cat "$dev/device")"
done
. /lib/partman/lib/lvm-base.sh
db_get partman-auto-lvm/new_vg_name && vg=$RET
db_get partman-auto/expert_recipe_file && recipe=$RET
vg_create "$vg" $pvs || exit 1
vg_lock_pvs "$vg" $pvs
perform_recipe_by_lvm "$vg" "$recipe" || exit 1
