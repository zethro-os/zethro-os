#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# Questions 4 to 6 of 03-installer sec. 2 in their order (IN-08, IN-17, IN-18, IN-21;
# STANDARD LG-02), run by partman/early_command before partman touches a unit: question 4;
# disk.sh, question 5 in the plain entries, the first unit in the custom partitioning
# entries (zethro/custom=true); passphrase.sh in the plain entries; sshkey.sh, question 6;
# then partman's method, so it partitions without a question and nothing is written before
# the last answer, or custom.sh, which opens partman's menu once. Also the hook that gives
# GRUB the disk of /boot on BIOS (IN-15).
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
debconf-loadtemplate zethro /cdrom/preseed/zethro.templates
cp /cdrom/preseed/bootdev.sh /lib/partman/finish.d/30zethro_bootdev
chmod 0755 /lib/partman/finish.d/30zethro_bootdev
cp /cdrom/zethro/zethro-di /tmp/zethro-di
chmod 0755 /tmp/zethro-di
custom=false
case " $(cat /proc/cmdline) " in
	*" zethro/custom=true "*) custom=true ;;
esac
db_input critical zethro/encrypt || true
db_go || true
db_get zethro/encrypt
encrypt=$RET
sh /cdrom/preseed/disk.sh "$custom"
if [ "$custom" != true ] && [ "$encrypt" = true ]; then
	sh /cdrom/preseed/passphrase.sh
fi
sh /cdrom/preseed/sshkey.sh ask
if [ "$custom" = true ]; then
	sh /cdrom/preseed/custom.sh "$encrypt"
	exit 0
fi
[ "$encrypt" = true ] && method=crypto || method=lvm
db_set partman-auto/method "$method"
