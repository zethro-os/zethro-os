#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The security options of R-SEC-10 (03-installer IN-14; STANDARD LG-02). `ask <edition>`, by
# partman/early_command: zethro/options at priority low, for the expert entry alone, strict on
# the server alone; the chosen packages added to pkgsel/include. `write`, by the late command:
# each chosen name as a fixed line of /target/etc/zethro/options, nothing of the answer copied.
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
case "${1:-}" in
	ask)
		case "${2:-}" in
			desktop | server) edition=$2 ;;
			*) exit 1 ;;
		esac
		debconf-loadtemplate zethro /cdrom/preseed/zethro.templates
		choices='usbguard, auditd'
		descriptions='USBGuard, auditd with the baseline rules'
		if [ "$edition" = server ]; then
			choices="$choices, strict"
			descriptions="$descriptions, the strict profile"
		fi
		db_subst zethro/options CHOICES "$choices"
		db_subst zethro/options DESCRIPTIONS "$descriptions"
		db_input low zethro/options || true
		db_go || true
		db_get zethro/options
		packages= # 02-base PK-06: each named as its option
		for name in usbguard auditd; do
			case ", $RET," in *", $name,"*) packages="$packages $name" ;; esac
		done
		[ -z "$packages" ] || { db_get pkgsel/include && db_set pkgsel/include "$RET$packages"; }
		;;
	write)
		edition=$(cat /target/etc/zethro/edition)
		db_get zethro/options
		out=/target/etc/zethro/options
		rm -f "$out"
		for name in usbguard auditd strict; do
			case ", $RET," in
				*", $name,"*) [ "$name" = strict ] && [ "$edition" != server ] ||
					printf '%s\n' "$name" >>"$out" ;;
			esac
		done
		[ ! -f "$out" ] || chmod 0644 "$out" ;;
	*) exit 1 ;;
esac
