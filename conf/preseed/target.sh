#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 03-installer IN-18 (STANDARD LG-02), copied by custom.sh as finish.d/54zethro_target: the
# partitioner entered again after the base system (H-43). partman's init.d/10umount_target
# unmounts all below /target, /target/dev and the medium on /target/media/cdrom too, which
# only base-installer binds, once, so grub-install finds no device and apt asks for the
# medium (V, partman-base 237, base-installer 1.226); partman-crypto's finish.d/55crypto_config
# appends each volume to crypttab, so it is removed here and written whole again (V, 134).
set -e
rm -f /target/etc/crypttab
bind() {
	[ -d "$2" ] && [ ! -L "$2" ] || return 0
	grep -q "^[^ ]* $2 " /proc/mounts || mount --bind "$1" "$2"
}
bind /dev /target/dev
if grep -q '^[^ ]* /cdrom ' /proc/mounts; then
	bind /cdrom /target/media/cdrom
fi
