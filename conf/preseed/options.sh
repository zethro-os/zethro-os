#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# The security options of R-SEC-10 (03-installer IN-14; STANDARD LG-02), run by the late
# command after sshkey.sh: asks zethro/options at priority low, so only the expert entry shows
# it, the strict profile among the choices on the server alone, and writes each chosen name
# as a fixed line of /target/etc/zethro/options; nothing of the answer is copied. Then it
# installs the chosen options' packages from the image, bound in the target (IN-14).
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
debconf-loadtemplate zethro /cdrom/preseed/zethro.templates
edition=$(cat /target/etc/zethro/edition)
if [ "$edition" = server ]; then
	db_subst zethro/options CHOICES 'usbguard, auditd, strict'
	db_subst zethro/options DESCRIPTIONS 'USBGuard, auditd with the baseline rules, the strict profile'
else
	db_subst zethro/options CHOICES 'usbguard, auditd'
	db_subst zethro/options DESCRIPTIONS 'USBGuard, auditd with the baseline rules'
fi
db_input low zethro/options || true
db_go || true
db_get zethro/options
chosen=$RET
out=/target/etc/zethro/options
rm -f "$out"
for name in usbguard auditd strict; do
	case ", $chosen," in
		*", $name,"*)
			if [ "$name" = strict ] && [ "$edition" != server ]; then
				continue
			fi
			printf '%s\n' "$name" >>"$out"
			;;
	esac
done
if [ -f "$out" ]; then
	chmod 0644 "$out"
	# 02-base PK-06: the options' packages, each named as its option, from the image.
	packages=$(grep -v '^strict$' "$out" || true)
	if [ -n "$packages" ]; then
		mkdir -p /target/media/cdrom
		mount --bind /cdrom /target/media/cdrom
		status=0
		# shellcheck disable=SC2086 # one word per name, each from the fixed list above
		apt-install $packages || status=$?
		umount /target/media/cdrom
		exit "$status"
	fi
fi
