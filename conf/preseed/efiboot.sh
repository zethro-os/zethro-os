#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 03-installer IN-16, from the late command on UEFI: an entry Zethro OS for the loader that
# grub-installer registered, \EFI\debian\shimx64.efi on the ESP, first in BootOrder
# (efibootmgr -c puts it there), and the entries labelled debian removed. in-target logs a
# command's output, so the list is read back through a file of the target; in-target speaks
# to debconf on this script's input and output, so it runs neither in a pipe nor with its
# input redirected (E, D10.6: either left a reply unread and the next question was shown).
set -eu

# The facts on the console, so a cell shows where this stopped.
say() { printf 'efiboot: %s\n' "$*" >/dev/console; }
esp=$(awk '$2 == "/target/boot/efi" { print $1 }' /proc/mounts)
say "esp ${esp:-none}"
if [ -x /target/usr/bin/efibootmgr ]; then say "efibootmgr in the target"; else
	say "no efibootmgr"; fi
say "efivars $(find /target/sys/firmware/efi/efivars -type f 2>/dev/null | wc -l)"
part=$(printf '%s' "$esp" | sed 's/.*[^0-9]//')
disk=$(printf '%s' "$esp" | sed 's/[0-9]*$//; s/\([0-9]\)p$/\1/')
say "disk ${disk:-none} part ${part:-none}"
in-target efibootmgr -q -c -d "$disk" -p "$part" -L 'Zethro OS' \
	-l '\EFI\debian\shimx64.efi'
say "entry made"
in-target sh -c 'efibootmgr >/tmp/zethro-efi.txt'
old=$(awk '/^Boot[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]\*? debian(\t|$)/ {
	print substr($1, 5, 4) }' /target/tmp/zethro-efi.txt)
for n in $old; do
	in-target efibootmgr -q -b "$n" -B
	say "entry $n removed"
done
rm -f /target/tmp/zethro-efi.txt
say "done"
