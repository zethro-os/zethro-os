#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# 03-installer IN-16, from the late command on UEFI: an entry Zethro OS for the loader that
# grub-installer registered, \EFI\debian\shimx64.efi on the ESP, first in BootOrder
# (efibootmgr -c puts it there), and the entries labelled debian removed. in-target logs a
# command's output, so the list is read back through a file of the target. Fixed strings.
set -eu

esp=$(awk '$2 == "/target/boot/efi" { print $1 }' /proc/mounts)
part=$(printf '%s' "$esp" | sed 's/.*[^0-9]//')
disk=$(printf '%s' "$esp" | sed 's/[0-9]*$//; s/\([0-9]\)p$/\1/')
in-target efibootmgr -q -c -d "$disk" -p "$part" -L 'Zethro OS' -l '\EFI\debian\shimx64.efi'
in-target sh -c 'efibootmgr >/tmp/zethro-efi.txt'
awk '/^Boot[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]\*? debian(\t|$)/ {
	print substr($1, 5, 4) }' /target/tmp/zethro-efi.txt | while read -r n; do
	in-target efibootmgr -q -b "$n" -B
done
rm -f /target/tmp/zethro-efi.txt
