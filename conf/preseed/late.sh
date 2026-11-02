#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# Preseed late command of 03-installer (IN-03, IN-05, IN-07; STANDARD LG-02): writes the
# edition and stage files for stage 2, puts the installed system's sources file in place, and
# installs the Zethro packages from the image's pool after every pool file matched its SHA-256.
# Fixed strings only; the one argument, the edition, is checked against its two values.
set -eu

case "${1:-}" in
	desktop | server) edition=$1 ;;
	*)
		echo "late.sh: the edition must be desktop or server" >&2
		exit 1
		;;
esac

# IN-03: /etc/zethro/edition and /etc/zethro/stage, read by zethro-setup.
mkdir -p /target/etc/zethro
printf '%s\n' "$edition" >/target/etc/zethro/edition
printf '1\n' >/target/etc/zethro/stage

# 06-network SS-07: SSH over the network only; the generator of SSH over AF_VSOCK masked
# before the first boot.
mkdir -p /target/etc/systemd/system-generators
ln -sf /dev/null /target/etc/systemd/system-generators/systemd-ssh-generator

# IN-05: the live sources of 02-base sec. 1, written by the image builder from conf/base.zon.
cp /cdrom/zethro/debian.sources /target/etc/apt/sources.list.d/debian.sources

# IN-07, IN-02: the pool, checked before anything of it is used (SC-03); the Zethro packages.
mkdir -p /target/var/lib/zethro
cp -r /cdrom/zethro/pool /target/var/lib/zethro/
(cd /target/var/lib/zethro/pool && sha256sum -c SHA256SUMS)
# 08-pipeline RP-02, RP-10: the zethro source, its key and zethro-verify (amd64), first.
for deb in /target/var/lib/zethro/pool/zethro-keyring_*_amd64.deb; do
	in-target dpkg -i "/var/lib/zethro/pool/${deb##*/}"
done
for deb in /target/var/lib/zethro/pool/zethro-*_amd64.deb; do
	case ${deb##*/} in zethro-keyring_*) continue ;; esac
	in-target dpkg -i "/var/lib/zethro/pool/${deb##*/}"
done

# IN-16: the system names itself; Debian's os-release diverted, kept beside as .debian.
in-target dpkg-divert --package zethro-setup --divert /etc/os-release.debian \
	--rename /etc/os-release
cp /cdrom/zethro/os-release /target/etc/os-release

# IN-16: on UEFI, the entry Zethro OS first in BootOrder (efiboot.sh).
if [ -d /sys/firmware/efi ]; then sh /cdrom/preseed/efiboot.sh; fi
