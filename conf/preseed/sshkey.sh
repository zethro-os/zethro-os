#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# Question 6 of 03-installer sec. 2 (IN-09, IN-11; STANDARD LG-02), run by the late command
# after late.sh: asks zethro/ssh-key until the answer is empty or zethro-di accepts it, then
# writes the accepted line as the authorized_keys of the user of question 3. A public key is
# no secret; the answer is never echoed all the same (ST-06).
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
debconf-loadtemplate zethro /cdrom/preseed/zethro.templates
cp /cdrom/zethro/zethro-di /tmp/zethro-di
chmod 0755 /tmp/zethro-di
while :; do
	db_input critical zethro/ssh-key || true
	db_go || true
	db_get zethro/ssh-key
	[ -n "$RET" ] || exit 0
	if printf '%s\n' "$RET" | /tmp/zethro-di sshkey >/tmp/zethro-key; then
		break
	fi
	db_input critical zethro/ssh-key-invalid || true
	db_go || true
	db_fset zethro/ssh-key seen false
done
db_get passwd/username
user=$RET
case $user in
	'' | *[!a-z0-9_-]*) exit 1 ;;
esac
mkdir -p "/target/home/$user/.ssh"
cp /tmp/zethro-key "/target/home/$user/.ssh/authorized_keys"
chmod 0700 "/target/home/$user/.ssh"
chmod 0600 "/target/home/$user/.ssh/authorized_keys"
in-target chown -R "$user:$user" "/home/$user/.ssh"
