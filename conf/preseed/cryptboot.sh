#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The guard of 03-installer IN-18 (STANDARD LG-02), copied by custom.sh under two names. As
# choose_partition/35crypto/do_option it stands before partman-crypto's `Configure
# encrypted volumes`, Debian's do_option.debian, and so before the passphrase; as
# check.d/06zethro_boot, when partitioning finishes. Either refuses a partition for
# encryption while no partition is mounted on /boot, with zethro/crypto-no-boot on screen,
# and returns to partman's menu.
# Not `set -u`: partman's shell libraries read variables they may not have set.
# shellcheck source=/dev/null # partman's library, not on the build machine
. /lib/partman/lib/base.sh
crypt=no
boot=no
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
		[ "$(cat "$id/method" 2>/dev/null)" = crypto ] && crypt=yes
		[ "$(cat "$id/mountpoint" 2>/dev/null)" = /boot ] && boot=yes
	done
done
if [ "$crypt $boot" = "yes no" ]; then
	db_fset zethro/crypto-no-boot seen false
	db_input critical zethro/crypto-no-boot || true
	db_go || true
	case "$0" in
		*/check.d/*) exit 1 ;;
		*) exit 0 ;;
	esac
fi
case "$0" in
	*/35crypto/do_option) exec /lib/partman/choose_partition/35crypto/do_option.debian "$@" ;;
esac
exit 0
