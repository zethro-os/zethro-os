#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# Question 4 of 03-installer sec. 2 (IN-08; STANDARD LG-02), run by partman/early_command
# under the installer's debconf frontend: asks zethro/encrypt and sets partman's method,
# encrypted LVM or LVM, so the installer's own question of the method is never shown; on a
# machine with several disks also the guided method's answer, so question 5 follows at once
# (V, partman-auto 177 display.d/10initial_auto; partman-base 237 debconf_select); and the
# hook that gives GRUB the disk of /boot on BIOS (IN-15). The expert entry, at priority low,
# gets the hook and nothing else: its partitioning is the user's (IN-08, D10.8).
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
debconf-loadtemplate zethro /cdrom/preseed/zethro.templates
cp /cdrom/preseed/bootdev.sh /lib/partman/finish.d/30zethro_bootdev
chmod 0755 /lib/partman/finish.d/30zethro_bootdev
db_get debconf/priority
if [ "$RET" = low ]; then
	db_fset partman/choose_partition seen false
	exit 0
fi
db_input critical zethro/encrypt || true
db_go || true
db_get zethro/encrypt
if [ "$RET" = true ]; then
	method=crypto
else
	method=lvm
fi
db_set partman-auto/method "$method"
db_set partman-auto/init_automatically_partition "some_device_$method"
db_fset partman-auto/init_automatically_partition seen true
