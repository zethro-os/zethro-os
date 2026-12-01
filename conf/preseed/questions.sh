#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The order of Zethro's questions of 03-installer sec. 2 (IN-21, IN-22; STANDARD LG-02), run
# by encrypt.sh with `true` in the custom partitioning entries: question 4; question 5
# (disk.sh); the passphrase (passphrase.sh), in the custom entries partman-crypto's (IN-18);
# question 6 (sshkey.sh). A step leaves with 0 answered, 30 went back, 31 asked nothing; the
# walk goes forward on 0, back on 30, and over a step that asked nothing in the direction
# it goes. At question 4 `Go Back` asks it again.
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
custom=${1:-false}
again() {
	case $1 in
		1) q=zethro/encrypt ;;
		2) q=zethro/disk ;;
		3) q="partman-crypto/passphrase partman-crypto/passphrase-again" ;;
		4) q=zethro/ssh-key ;;
	esac
	for n in $q; do db_fset "$n" seen false; done
}
run() {
	case $1 in
		1) db_input critical zethro/encrypt || true
			db_go || return $?
			db_get zethro/encrypt
			encrypt=$RET ;;
		2) sh /cdrom/preseed/disk.sh "$custom" ;;
		3) if [ "$encrypt" != true ] || [ "$custom" = true ]; then return 31; fi
			sh /cdrom/preseed/passphrase.sh ;;
		4) sh /cdrom/preseed/sshkey.sh ask ;;
	esac
}
i=1
dir=1
while [ "$i" -le 4 ]; do
	rc=0
	[ "$dir" = 1 ] || again "$i"
	run "$i" || rc=$?
	case $rc in
		30) dir=-1 ;;
		31) ;;
		0) dir=1 ;;
		*) exit "$rc" ;;
	esac
	i=$((i + dir))
	[ "$i" -ge 1 ] || { i=1; dir=1; }
done
