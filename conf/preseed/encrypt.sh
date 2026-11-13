#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# Questions 4 to 6 of 03-installer sec. 2 (IN-08, IN-17, IN-18, IN-21, IN-22; STANDARD LG-02),
# run by partman/early_command before partman touches a unit: questions.sh asks them in
# their order, `Go Back` returning to the one before; then partman's method, so it
# partitions without a question and nothing is written before the last answer, or custom.sh
# (zethro/custom=true), which leaves partman on its menu (H-38). Also the hook that gives GRUB the
# disk of /boot on BIOS (IN-15), and target.sh for a partitioner entered again (H-43, H-44).
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
debconf-loadtemplate zethro /cdrom/preseed/zethro.templates
cp /cdrom/preseed/bootdev.sh /lib/partman/finish.d/30zethro_bootdev
chmod 0755 /lib/partman/finish.d/30zethro_bootdev
cp /cdrom/preseed/target.sh /lib/partman/finish.d/54zethro_target
chmod 0755 /lib/partman/finish.d/54zethro_target
cp /cdrom/zethro/zethro-di /tmp/zethro-di
chmod 0755 /tmp/zethro-di
custom=false
case " $(cat /proc/cmdline) " in
	*" zethro/custom=true "*) custom=true ;;
esac
sh /cdrom/preseed/questions.sh "$custom"
db_get zethro/encrypt
encrypt=$RET
if [ "$custom" = true ]; then
	sh /cdrom/preseed/custom.sh "$encrypt"
	exit 0
fi
[ "$encrypt" = true ] && method=crypto || method=lvm
db_set partman-auto/method "$method"
