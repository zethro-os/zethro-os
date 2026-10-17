#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Preseed late command of 03-installer (IN-03, IN-05; HACKING LG-02): writes the edition and
# stage files for stage 2 and puts the installed system's sources file in place. Fixed
# strings only; the one argument, the edition, is checked against its two values (SC-02).
set -eu

case "${1:-}" in
	desktop | server) edition=$1 ;;
	*)
		echo "late.sh: the edition must be desktop or server" >&2
		exit 1
		;;
esac

# IN-03: /etc/zethro/edition and /etc/zethro/stage, read by zethro-setup.
mkdir -p /target/etc/zethro
printf '%s\n' "$edition" >/target/etc/zethro/edition
printf '1\n' >/target/etc/zethro/stage

# IN-05: the live sources of 02-base sec. 1, written by the image builder from conf/base.zon.
cp /cdrom/zethro/debian.sources /target/etc/apt/sources.list.d/debian.sources
