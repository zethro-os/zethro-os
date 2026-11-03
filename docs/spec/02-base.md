# 02 Base system and packages

Specification chapter 2. Revision 23, 2026-11-02. Depends on: 01-overview.

Debian 13 "trixie", released 2025-08-09, kernel 6.12 LTS, GCC 14.2, Python 3.13, Xfce 4.20,
supported for five years (Debian release announcement).

## 1. Base

| Item | Value |
|---|---|
| Suite | `trixie` (Debian 13), components `main contrib non-free non-free-firmware` |
| Mirror for builds | `deb.debian.org` through a snapshot date pinned in `conf/base.zon`, so a build is repeatable; the installed system uses `deb.debian.org` live and, from D07.1, the `zethro` repository of 08-pipeline RP-02 |
| Kernel | Debian's `linux-image-amd64` (6.12 LTS); tuned editions are release 2.0 |
| Firmware | `firmware-linux`, `firmware-iwlwifi`, `firmware-realtek`, `firmware-amd-graphics`, `intel-microcode`, `amd64-microcode` |
| Init | systemd as Debian ships it; no service enabled that the chapters do not name |
| File system | ext4 on LVM; LUKS2 when encryption is chosen; GPT; UEFI with Debian's signed shim and GRUB; BIOS boot kept for old machines and VirtualBox defaults |
| Locale | UTF-8 everywhere; language from the installer; `C.UTF-8` for services |
| Time | UTC on the hardware clock; the user's zone for the desktop |
| Users | One administrator created by the installer, in `sudo`; root locked |

## 2. Package lists

The lists under `conf/packages/`: `server.list`, installed on both editions; `desktop.list`,
which includes it; `server-only.list`, the packages of the server edition alone, which the
image builder adds to the server preseed only and the desktop list never includes
(STANDARD PL-02); `uefi.list` and `bios.list`, the boot loader of each firmware (PK-05);
from D10.1 `options.list`, the packages of the security options of R-SEC-10, which no edition
installs unless the option is chosen (PK-06). Each line is a package name, optionally with a
pinned version and the rule ID that put it
there.

| # | Rule |
|---|---|
| PK-01 | A package enters a list only with a requirement or a chapter rule that names it. A reviewer can delete any line without a citation. |
| PK-02 | The lists are the contract: the installer and `zethro-setup` install exactly these plus their dependencies, and `zethro-doctor` fails on a package that is installed and neither listed nor a dependency. |
| PK-03 | Recommends are off (`APT::Install-Recommends "false"`); what is needed is listed. |
| PK-04 | A package removed from a list is purged by `zethro-update` on the next release, with a line in the changelog. |
| PK-05 | The boot loader depends on the firmware: the UEFI packages are in `uefi.list`, the BIOS package in `bios.list`, and no edition list includes either. The installer image gives each firmware its own preseed, which installs the edition list and that firmware's list; `grub-installer` then installs GRUB for that firmware. V, D01.2: `grub-installer` alone installs the unsigned `grub-efi-amd64`, which Secure Boot refuses. Nothing brings in the signed image: `grub-efi-amd64` declares no Recommends, `shim-signed` depends on `grub-efi-amd64-bin | systemd-boot` and neither depends on nor recommends `grub-efi-amd64-signed`, and only `grub-efi-amd64-signed` recommends `shim-signed` (V, `apt-cache` on the build machine and the DVD-1 index, docs review round 2); so `uefi.list` names the signed image. The doctor accepts the list of the running firmware (PK-02). V, D01.2: with both families in the server list, `grub-installer` failed on BIOS because `shim-signed` depends on `grub-efi-amd64-bin` and `grub-efi-amd64-signed` is protected. |

Server list, by group (versions are Debian 13's unless pinned). Each group is a rule: a list
line cites its group's rule first, then the requirement it serves (PK-01, PL-01).

| Rule | Group | Packages |
|---|---|---|
| PK-06 | Options | `options.list`: `usbguard` and `auditd`, the packages of the options of R-SEC-10 (07-security HD-04). The pool of 03-installer IN-07 carries them and their dependencies on both editions, so a chosen option installs offline; `zethro-setup` installs the package of each option `/etc/zethro/options` names, and the doctor counts it as listed (PK-02) on a system that chose it (decision of the project owner, D10; from D10.10 no install asks them, 03-installer IN-14) |
| PK-10 | Kernel and firmware | The kernel and firmware of sec. 1 |
| PK-11 | System | `systemd`, `systemd-timesyncd`, `systemd-resolved`, `sudo`, `locales`, `tzdata`, `ca-certificates`, `apt-transport-https`, `gnupg`, `needrestart`, `lvm2`, `cryptsetup`, `plymouth` |
| PK-05 | Boot loader | UEFI: `grub-efi-amd64`, `grub-efi-amd64-signed`, `shim-signed`, `efibootmgr`; BIOS: `grub-pc` |
| PK-12 | Network | `netplan.io`, `systemd-networkd` (part of systemd), `openssh-server`, `openssh-client`, `net-tools`, `iproute2`, `bind9-dnsutils` (1), `traceroute`, `mtr-tiny`, `tcpdump`, `nmap`, `netcat-openbsd`, `iperf3`, `ethtool`, `whois`, `curl`, `wget`, `rsync`, `iputils-ping`, `iputils-tracepath`, `nftables` |
| PK-13 | Security | `apparmor`, `apparmor-utils` (not `apparmor-profiles`, 07 HD-11), `libpam-tmpdir`, `libpam-pwquality` (07 sec. 4 Login), `mokutil` (07 HD-10), `lynis`, `debsums`, `acct`, `sysstat` (07 sec. 4 Accounting), `apt-listchanges` (07 sec. 4 Package tools; not `apt-show-versions`, 07 sec. 4.1), `fail2ban` (server edition only: `server-only.list`, 06-network SS-06) |
| PK-14 | Shell and tools | `zsh`, `zsh-autosuggestions`, `zsh-syntax-highlighting`, `fzf`, `bash-completion`, `nano`, `micro`, `mc`, `htop`, `tmux`, `tree`, `jq`, `ripgrep`, `fd-find`, `bat`, `unzip`, `zip`, `less`, `man-db`, `manpages`, `manpages-dev`, `file`, `lsof`, `strace`, `pciutils`, `usbutils`, `dmidecode`, `smartmontools` |
| PK-15 | Development | `build-essential` (GCC 14, make), `gdb`, `gcc-doc`, `gdb-doc` (5), `pkg-config`, `git`, `python3`, `python3-pip`, `python3-venv`, `python3-dev`, `cmake`, `ninja-build` |
| PK-16 | Zethro | `zethro-setup`, `zethro-doctor`, `zethro-update`, `zethro-examples`, `zethro-keyring` (08-pipeline RP-02, D07.1), `zethro-doc` (05-shell-tools DV-06, D10.9), `zethro-verify` (08-pipeline RP-10, D10.13) |
| PK-20 | Core readiness | `bpftool` (R-RT-01, the eBPF tool; 6) |
| PK-21 | Identity | `fastfetch` (D10.6): the system's name, release and mark at a command, with the configuration of 05-shell-tools ZW-05 (decision of the project owner, D10.6; V, not on the 13.7.0 netinst, so it comes from the pool) |

(1) V, Debian 13 archive, 2026-10-18: `dnsutils` is not a package in trixie;
`bind9-dnsutils` provides `dig` and `nslookup` and the virtual name `dnsutils`, and pulls
`bind9-host` for `host`. `systemd-networkd` is shipped in `systemd` (V, same source).

Desktop list adds:

| Rule | Group | Packages |
|---|---|---|
| PK-17 | Desktop | `xfce4` (4.20), `xfce4-goodies` subset: `xfce4-terminal`, `xfce4-whiskermenu-plugin`, `xfce4-pulseaudio-plugin`, `xfce4-power-manager`, `xfce4-power-manager-plugins` (2), `xfce4-screenshooter`, `thunar-archive-plugin`, `xfce4-genmon-plugin` (the reboot notice, 07 sec. 3); `lightdm`, `lightdm-gtk-greeter`, `light-locker` (3); `xorg`; `network-manager`, `network-manager-gnome`; `blueman`; `pipewire`, `pipewire-pulse`, `wireplumber`; `cups`, `system-config-printer` |
| PK-18 | Applications | `firefox-esr`, `thunar`, `mousepad`, `ristretto`, `atril`, `file-roller`, `galculator`, `xfce4-settings` |
| PK-19 | Look | `zethro-theme` (04), `orchis-gtk-theme`, `papirus-icon-theme`, `fonts-inter`, `fonts-jetbrains-mono`, `fonts-noto-color-emoji`, `plymouth-label` (4) |
| - | Editors | Lite XL from upstream (05), not a package |

The desktop list holds PK-17 and PK-18 from D03.1; PK-19, the look, enters with the theme
(D03.2), whose package `zethro-theme` it names. V, D03.1: DVD-1 of 13.0 carries every
package of PK-17 and PK-18 but `galculator`, which the pool of IN-07 brings.
(2) V, D03.1: the battery plugin of the top bar is in its own package; without it the
panel finds no `power-manager-plugin`.
(3) The screen locker of Super+L (04 sec. 1 Keyboard): `xflock4` finds it, and it locks
through LightDM, whose greeter unlocks (decision of the project owner, D03.1; V, on DVD-1).
(4) V, D03.2: Debian 13 has no `materia-gtk-theme`; DVD-1 carries `papirus-icon-theme` and
`fonts-noto-color-emoji`, not `fonts-inter` or `fonts-jetbrains-mono`, which the pool would
bring. From D03.2 the desktop list holds `zethro-theme`, `papirus-icon-theme` and
`fonts-noto-color-emoji`; `plymouth-themes` waited for the Plymouth skin, which D06.1 made a theme
of its own, so the list names `plymouth-label` instead, the text of that theme (04 BT-03; V, D06.1:
on DVD-1, 24.004.60-5, as `plymouth`). From D04.1,
by decision of the project owner (D03.2 answers), the pool of IN-07 brings `fonts-inter`
4.1+ds-1, `fonts-jetbrains-mono` 2.304+ds-5 and `orchis-gtk-theme` 2024-11-03+ds-1, the
Material base theme Debian 13 ships in place of Materia (04 TH-05); V: their dependencies
(`gnome-themes-extra`, `gtk2-engines-murrine`, `libgtk-3-common`, `libgtk2.0-common`) are on
DVD-1 at the versions of the 13.7 index.
(5) The manual pages of GCC and GDB (R-TOOL-05): Debian ships them in `gcc-doc` (contrib, with
`gcc-doc-base`) and `gcc-14-doc` and `gdb-doc` (non-free), which the sources of sec. 1 carry (V, the
13.7 index; decision of the project owner, D04.1 answers).
(6) R-RT-01's eBPF tools: `bpftool`, built from the kernel's source, 7.5.0+6.12.107-1 for the
kernel of 13.7 (V, the 13.7 index), 2 MiB installed, on both editions, since the server list
is installed on both. `bpftrace` is not listed: with its LLVM and Clang libraries it adds
270 MiB to the server, whose disk limit of R-BASE-03 has 442 MiB left (V, the 13.7 index:
`libllvm19`, `libclang-cpp19`, `libclang1-19`, `libbpfcc`, `libz3-4`; E, D09.1: 2118 of 2560
MiB); an administrator installs it from Debian. Both work for root alone, since
`kernel.unprivileged_bpf_disabled = 1` stays (07-security sec. 4) (builder decision, D10.1,
owner to confirm).

## 3. Upstream extras

`conf/upstream.zon` pins: name, version, URL, SHA-256 as 64 hexadecimal characters, install
path, the edition that installs it, the leading directories its archive holds and the program
it links into `/usr/local/bin`.

| Name | Version | Path | Why not Debian |
|---|---|---|---|
| Zig | 0.17.0 | `/opt/zig-0.17.0`, link `/opt/zig`, `/usr/local/bin/zig`; both editions | Debian ships an older Zig |
| Lite XL | version pinned in `conf/upstream.zon` | `/opt/lite-xl-<version>`, link `/opt/lite-xl`, `/usr/local/bin/lite-xl`, desktop entry; desktop edition | Not packaged in Debian 13 |
| Starship | version pinned in `conf/upstream.zon` | `/opt/starship-<version>`, link `/opt/starship`, `/usr/local/bin/starship`; both editions | Not packaged in Debian 13 |

| # | Rule |
|---|---|
| UP-01 | An archive is downloaded by `zethro-setup` over HTTPS with certificate verification against `ca-certificates`, its SHA-256 compared with the pinned value, and unpacked only on a match. A mismatch stops the step. |
| UP-02 | Versions change only by a commit to `conf/upstream.zon` with the new checksum, through the normal review; the version pinned is upstream's current release at the time of the pin. A project that publishes no checksum file is pinned by the digest its release host records for the asset at pin time (Lite XL: GitHub's digest; decision of the project owner, D04.1). |
| UP-03 | `zethro-update` replaces an extra by installing the new version next to the old and switching the link; the old version is removed on the next successful boot. |
| UP-04 | `conf/upstream.zon` also names the hosts an archive may come from (STANDARD ZT-04). On a test image the archives come from the image's pool (03-installer IN-07): `zethro-setup` takes an archive from `/var/lib/zethro/pool` when it is there and matches its SHA-256, and downloads it (UP-01) otherwise. |
| UP-05 | An archive is a `.tar.gz` or a `.tar.xz`; it is unpacked into `/opt/.<name>-<version>.new` without the leading directories the pin names, the program is required to exist there, and only then is the directory renamed to `/opt/<name>-<version>`; `/opt/<name>` and `/usr/local/bin/<program>` change by rename. V, D04.1: the Zig archive holds `zig-x86_64-linux-0.17.0/`, the Lite XL archive `lite-xl/`, the Starship archive the program alone. |
| UP-06 | Lite XL reads its colour schemes from `data/colors/` and loads every plugin of `data/plugins/` beside its program, for every user (V, `data/core/start.lua` of 2.1.8); the step writes the Zethro scheme and the plugin that selects it there before the rename, so a version is complete when it appears. The portable build needs only the C library (V, D04.1: `libm`, `libdl`, `libpthread`, `libc`). |

## 4. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version |
| 2 | 2026-10-18 | `bind9-dnsutils` for `dnsutils` (V); `fail2ban` in `server-only.list` (D01.1) |
| 3 | 2026-10-18 | PK-05: the boot loader per firmware (D01.2) |
| 4 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). |
| 5 | 2026-10-18 | PK-10 to PK-19: a rule per package group (D02.1 task 4) |
| 6 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). Lite XL version; D-06 note removed; lists of section 2; PK-05 package relations (V); Starship version and path |
| 7 | 2026-10-18 | Repository hygiene. Citations follow the new files |
| 8 | 2026-10-18 | UP-04: hosts and the pool for upstream archives (D02.2) |
| 9 | 2026-10-18 | Owner answers to D02.2: UP-02 pins the current release |
| 10 | 2026-10-18 | Desktop list: PK-17 and PK-18 in D03.1, PK-19 in D03.2 |
| 11 | 2026-10-18 | PK-17: `light-locker` (D03.1 answers) |
| 12 | 2026-10-19 | PK-19 note (4): what D03.2 installs (D03.2) |
| 13 | 2026-10-23 | PK-19 Orchis for Materia, the fonts from the pool (D03.2 answers); sec. 3 edition, layout and program of an archive; UP-05, UP-06 (D04.1) |
| 14 | 2026-10-23 | PK-15 GCC and GDB manual pages (5); UP-02 the digest of a project without a checksum file (D04.1 answers) |
| 15 | 2026-10-23 | PK-13 `libpam-pwquality`, `mokutil`; PK-17 `xfce4-genmon-plugin` (D05.1) |
| 16 | 2026-10-23 | PK-13 without `apparmor-profiles`; `acct`, `sysstat`, `apt-listchanges`, `apt-show-versions` (D05.1 answers) |
| 17 | 2026-10-23 | PK-13 without `apt-show-versions` (07 sec. 4.1, E, D05.1) |
| 18 | 2026-10-23 | PK-19 `plymouth-label` for `plymouth-themes` (D06.1) |
| 19 | 2026-10-24 | Mirror: the `zethro` repository; PK-16 `zethro-keyring` (D07.1) |
| 20 | 2026-10-29 | PK-06, `options.list` (D10 decisions); PK-20 `bpftool` and note (6) (D10.1) |
| 21 | 2026-10-31 | PK-21: `fastfetch` (D10.6) |
| 22 | 2026-11-01 | PK-16: `zethro-doc` (D10.9, decision of the project owner) |
| 23 | 2026-11-02 | PK-06: no install asks the options (D10.10, decision of the project owner) |
| 24 | 2026-11-02 | PK-16: `zethro-verify` (D10.13, decision of the project owner) |
| 25 | 2026-11-03 | PK-11: `unattended-upgrades` leaves both editions, `zethro-update` the only updater (D10.16, decision of the project owner; 07 UP-01) |
