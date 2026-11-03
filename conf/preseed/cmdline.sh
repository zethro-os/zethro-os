#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 03-installer IN-24, 07-security HD-17: the kernel command line that stage 2 writes (ST-15), at
# install time, so the first boot is quiet and stage 2 prints only its own lines. Another file
# of /etc/default/grub.d, sorted before stage 2's zethro.cfg and of the same value. Fixed
# strings only; run by the late command after late.sh.
set -eu

mkdir -p /target/etc/default/grub.d
printf '%s\n' 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash loglevel=3"' \
	>/target/etc/default/grub.d/zethro-cmdline.cfg
in-target update-grub
