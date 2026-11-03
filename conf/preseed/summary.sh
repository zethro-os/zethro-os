#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The summary of 03-installer IN-18 (STANDARD LG-02), copied by custom.sh as
# check.d/03zethro_summary: when partitioning finishes and before partman writes, every
# partition to be created, one line each, and the sentence that no existing partition is
# changed. A partition is new when its device is not yet below /sys/block. `Go Back` to the
# menu is the answer no, an exit of 1.
# Not `set -u`: partman's shell libraries read variables they may not have set.
# shellcheck source=/dev/null # partman's library, not on the build machine
. /lib/partman/lib/base.sh
list=
for dev in "$DEVICES"/*; do
	[ -d "$dev" ] || continue
	cd "$dev" || continue
	ids=
	open_dialog PARTITIONS
	# shellcheck disable=SC2034,SC2154 # read_line, partman's, sets each field
	while { read_line num id size type fs path name; [ "$id" ]; }; do
		[ "$fs" = free ] || ids="$ids $id:$path:$size"
	done
	close_dialog
	for item in $ids; do
		id=${item%%:*}
		rest=${item#*:}
		path=${rest%%:*}
		size=${rest#*:}
		part=${path#/dev/}
		unit=$(basename "$(cat device 2>/dev/null)")
		[ ! -d "/sys/block/$unit/$part" ] || continue
		use=$(cat "$id/mountpoint" 2>/dev/null)
		[ -n "$use" ] || use=$(cat "$id/method" 2>/dev/null)
		list="$list$path, $((size / 1000000)) MB, $use\n"
	done
done
[ -n "$list" ] || exit 0
logger -t zethro-summary "to be created: $list"
[ ! -f /tmp/zethro-unattended ] || exit 0
db_subst zethro/custom-summary LIST "$list"
db_fset zethro/custom-summary seen false
db_input high zethro/custom-summary || true
db_go || true
db_get zethro/custom-summary
[ "$RET" = true ] || exit 1
exit 0
