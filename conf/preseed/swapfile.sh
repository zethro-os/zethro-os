#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The swap of the encrypted custom layout (03-installer IN-18, IN-01; STANDARD LG-02), run by
# the late command: the custom partitioning entries make no swap partition when the root is
# encrypted, so the installed system gets the 2 GiB swap of the default entries as a file on
# its root, which is inside the encrypted volume. Nothing is done when /etc/fstab of the
# target already has a swap, as in every other entry (decision of the project owner, D10.17).
# Fixed strings only.
set -eu
case " $(cat /proc/cmdline) " in
	*" zethro/custom=true "*) ;;
	*) exit 0 ;;
esac
[ -f /target/etc/fstab ] || exit 0
if grep -q '[[:space:]]swap[[:space:]]' /target/etc/fstab; then exit 0; fi
dd if=/dev/zero of=/target/swapfile bs=1M count=2048
chmod 0600 /target/swapfile
in-target mkswap /swapfile
printf '%s\n' '/swapfile none swap sw 0 0' >>/target/etc/fstab
