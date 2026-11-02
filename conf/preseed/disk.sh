#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# Question 5 of 03-installer sec. 2 (IN-17; STANDARD LG-02), run by encrypt.sh: the units of
# zethro-di, the medium left out, asked as zethro/disk until the answer is a listed unit (a
# preseeded one too, IN-06), set as partman-auto/disk, the whole unit. With `true`, the
# custom partitioning entries (IN-18), no question: the first unit, for the proposal. No unit:
# zethro/no-disk, and partman stops. Leaves with 30 on `Go Back`, 31 without a question
# (IN-22).
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
if ! out=$(/tmp/zethro-di disks); then
	db_input critical zethro/no-disk || true
	db_go || true
	exit 1
fi
codes=$(printf '%s\n' "$out" | sed -n 1p)
descs=$(printf '%s\n' "$out" | sed -n 2p)
first=${codes%%,*}
if [ "${1:-}" = true ]; then
	db_set partman-auto/disk "$first"
	exit 31
fi
db_subst zethro/disk CHOICES "$codes"
db_subst zethro/disk DESCRIPTIONS "$descs"
while :; do
	db_input critical zethro/disk || true
	rc=0
	db_go || rc=$?
	[ "$rc" -ne 30 ] || exit 30
	db_get zethro/disk
	disk=$RET
	case ", $codes, " in
		*", $disk, "*) break ;;
	esac
	db_set zethro/disk "$first"
	db_fset zethro/disk seen false
done
db_set partman-auto/disk "$disk"
