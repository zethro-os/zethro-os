#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 03-installer IN-18 (STANDARD LG-02), copied by encrypt.sh as finish.d/54zethro_target for every
# entry: the partitioner entered again after the base system (H-43, H-44). partman's
# init.d/10umount_target unmounts /target/dev, which only base-installer binds, once, so
# grub-install finds no device and apt asks for the medium (V, partman-base 237,
# base-installer 1.226);
# partman-crypto's finish.d/55crypto_config appends each volume to crypttab, so it is removed here
# and written whole again (V, partman-crypto 134).
set -e
rm -f /target/etc/crypttab
[ -d /target/dev ] && [ ! -L /target/dev ] || exit 0
grep -q '^[^ ]* /target/dev ' /proc/mounts || mount --bind /dev /target/dev
