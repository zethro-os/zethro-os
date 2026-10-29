# 03 Installation

Specification chapter 3. Revision 22, 2026-10-29. Depends on: 01-overview, 02-base.

Two stages. Stage 1 is Debian's installer, driven by a Zethro preseed, which produces a
minimal system. Stage 2 is `zethro-setup`, started on first boot, which makes it Zethro OS.

## 1. The image

The installer image is Debian's `netinst` image for amd64 with these additions, assembled by
`zig build image` (08-pipeline sec. 2): the preseed file, the Zethro apt repository key, the
`zethro-setup` package and its dependencies in a local pool so stage 2 can start offline, the
boot menu with Zethro entries, the installer skin and the boot theme of 04-desktop sec. 2.1,
and the edition choice.

From D07.1 the base is Debian's netinst image of the pinned point release, 13.7.0, fetched
once from `cdimage.debian.org` and checked against Debian's signed `SHA256SUMS` and the
SHA-256 pinned in `conf/base.zon` (08-pipeline PB-05); until D07.1 it was the 13.0.0 DVD-1
kept on the build machine. The netinst holds the base system only, so every image, product
and test, carries its own pool of the edition's packages in the image's package repository,
and stage 1 installs from it (IN-07; decision of the project owner, D07.1). Nothing but the
netinst, the pool and the upstream archives of IN-07 is downloaded to build the image, and
each only once. Derived files are cached outside the repository.

| Boot entry | Effect |
|---|---|
| Install Zethro OS desktop | Graphical installer, desktop preseed |
| Install Zethro OS server | Graphical installer, server preseed |
| Install (expert, all questions) | Debian installer without the preseed |
| Rescue | Debian rescue mode |

## 2. Stage 1: preseed

Questions the user sees, in the installer's order; everything else is preset (R-INST-01).
The order is the Debian installer's own: its components ask in a fixed sequence, user before
disk (decision of the project owner, D06.1). The debconf names are those of the Debian 13.0
installer (V, D06.1); questions 4 and 6 are Zethro's own (IN-08, IN-09).

| # | Question | Debconf questions | Default |
|---|---|---|---|
| 1 | Language, with the country and, where the country has several, the time zone | `localechooser/languagelist`, `localechooser/shortlist` (with `localechooser/continentlist` and `localechooser/countrylist/*` for a country not on the short list), `time/zone` | English; the country and zone from the language |
| 2 | Keyboard | `keyboard-configuration/xkb-keymap` | From the language |
| 3 | User: full name, user name, password twice | `passwd/user-fullname`, `passwd/username`, `passwd/user-password`, `passwd/user-password-again` | - |
| 4 | Encrypt the disk | `zethro/encrypt`; when yes, after question 5, `partman-crypto/passphrase` and `partman-crypto/passphrase-again` (and `partman-crypto/weak_passphrase` for a passphrase under eight characters) | Yes, LUKS2 with a passphrase |
| 5 | Disk | `partman-auto/select_disk` | The first disk of the installer's list; whole disk, guided LVM |
| 6 | SSH public key (optional) | `zethro/ssh-key` | Empty: skipped, password login stays on until the first key is added (06-network SS-02) |

The country of question 1 is the installer's location question; the time zone is asked only
for a country with several zones, at high priority (V, `tzsetup` of tzsetup-udeb 0.132), and
both belong to question 1 (decision of the project owner, D06.1). The installer asks the time
zone after question 3, since its clock step follows the user step (V, menu items 2400 and 2600
of user-setup-udeb and clock-setup; partman is 4200). The names were read from the debconf
protocol of a test install (E, D06.1).

Preset values:

| Setting | Value | Rule |
|---|---|---|
| Mirror | None during the install: packages come from the image only (IN-05); the installed system's sources name `deb.debian.org` and the suite of 02-base | IN-05 |
| Partitioning | GPT; EFI system partition 512 MiB on UEFI, BIOS boot partition 1 MiB on BIOS; `/boot` 1 GiB ext4; LVM with `/` ext4 and swap of 2 GiB (no hibernation; the size does not follow RAM or disk) (encrypted together with `/` when chosen) | IN-01 |
| Encryption | When question 4 is yes: the LVM of the recipe inside one LUKS2 volume (cryptsetup's default format, V), `/boot` and the EFI system partition outside it; the disk is not overwritten with random data first (`partman-auto-crypto/erase_disks false`), so a reused disk should be wiped before the install (`docs/guides/install.md`; decision of the project owner, D06.1) | IN-08 |
| Packages | The server list, through the `pkgsel` include, plus `zethro-setup` from the local pool; until D07.1 only the list packages present on the base image; the rest, with their dependencies, from the pool of IN-07 in the `apt` step of stage 2 on a test image, recorded as pending on a product image; the boot loader of the firmware from that firmware's list, the preseed chosen by the boot entry (02-base PK-05) | IN-02 |
| Root | Locked; the user is in `sudo` | - |
| Time | UTC hardware clock; zone from question 1, changeable | - |
| Boot loader | GRUB on the EFI system partition, or the MBR of the install disk on BIOS machines | - |
| Services | SSH enabled; nothing else | - |
| First boot | `zethro-setup.service` enabled, runs once | IN-03 |

| # | Rule |
|---|---|
| IN-01 | The partition recipe lives in `conf/preseed/partman.recipe` and is unit-tested at 16, 32, 120, 256, 1024 and 8192 GiB. |
| IN-02 | The preseed installs only the locked list; `tasksel` installs no task. |
| IN-03 | Stage 1 writes `/etc/zethro/edition` (`desktop` or `server`) and `/etc/zethro/stage` (`1`); stage 2 reads them. |
| IN-04 | The preseed file is ASCII, commented line by line with the chapter rule it implements, and validated by `debconf-set-selections --checkonly` in `zig build check`. |
| IN-05 | The installer reads packages from the image only; no network mirror is used during stage 1, so an install is repeatable and offline. `late.sh` writes the edition and stage files and installs the sources file naming `deb.debian.org` for the installed system; from D07.1 it installs `zethro-keyring` with the Zethro packages, so the installed system has the `zethro` source and its key (08-pipeline RP-02). The test late command of a test image then replaces `/etc/apt/sources.list.d/zethro.sources` with one naming the runner's file server (09-testing MX-09). |
| IN-06 | Test images only (SC-10, built with `-Dtest`): a boot entry that installs unattended on the serial console, presetting the six questions with a test user whose password is locked and, as the answer of question 6, the test SSH public key generated per build, so the key takes the product's path (IN-09); the disk encrypted with a passphrase generated per build on a test image of the encrypted variant, plain on the plain one (from D08.1 a test image is built per variant of encryption and network, 09-testing MX-13; until then the server's was encrypted and the desktop's plain); the passphrase is written only into that image's generated test preseed and kept in the cache beside the test key, never committed and never logged (ST-06), and the cell types it at boot over the serial console (09-testing sec. 3, `unlock`); the question audit of IN-10; a sudoers file `/etc/sudoers.d/90-zethro-test` that lets the test user run `/usr/sbin/zethro-setup` and `/usr/sbin/zethro-doctor` alone without a password (so a cell can run stage 2 again, R-INST-03, and the doctor, which reads root-only state), and the installed system's kernel console on the first serial port, with `plymouth.enable=0` so the passphrase prompt of an encrypted disk is the console's and the cell can answer it (V, D06.1: Debian's plymouth 24.004.60 starts its splash in the initramfs on every boot unless told not to, `init-premount/plymouth`, and the prompt then shows on the display alone), through the GRUB package's own question `grub2/linux_cmdline` (V: that package is installed from the firmware's list before `grub-installer`, so the options after `---` do not reach it); on the desktop test image also `/etc/lightdm/lightdm.conf.d/90-zethro-test.conf`, which logs the test user in after the greeter has shown for 30 seconds, so a cell sees the login screen and then a session (09-testing sec. 3); never in a published image. A test image also has, second in its menus, the entry `screens` for the screenshot cells of 09-testing MX-16: the graphical installer with the skin (IN-12) and the preseed `zethro-<edition>-<firmware>-screens.cfg`, the image's preseed with the overlay `conf/preseed/screens.cfg`, which answers the questions as the test overlay does but the language with its location and the disk, and installs plain; the cell gives the guest a second, empty disk, so the installer asks question 5 (E, D08.2: with one disk it asks for none) (builder decision, D08.2). On UEFI the test image's GRUB menu is drawn on the screen with the image's theme as well as on the serial line (`terminal_output serial gfxterm`), so a screenshot cell saves it; the installed test system's GRUB is on the serial line alone, since the unattended install ran there (E, D08.2: Debian's grub-installer then sets the serial terminal). On BIOS the test image's isolinux shows its `boot:` prompt for 3 seconds before the unattended entry starts (`prompt 1`, `timeout 30`), so a screenshot cell can type another entry's label (09-testing MX-16; builder decision, D08.2). |
| IN-07 | The packages of the edition lists and the boot loader lists that the netinst lacks, with the dependencies they need on a stage-1 system, are fetched once on the build machine from `deb.debian.org`, each pinned by version and SHA-256 in `conf/packages/pool.lock` (08-pipeline PB-01), and kept in the cache. Every image, product and test, carries them in its own package repository, the netinst's extended as debian-cd builds one: each file under `/pool` at the `Filename` of its lock entry, beside the netinst's; `/dists/trixie/<component>/binary-amd64/Packages.gz` holding the netinst's stanzas and those of the pool; `/dists/trixie/Release` with the new indexes' digests and every component. Stage 1 then installs every list package from the image (decision of the project owner, D07.1). The repository is unsigned as Debian's own images are: the installer trusts the medium (V: neither DVD-1 of 13.0.0 nor the netinst of 13.7.0 carries `Release.gpg` or `InRelease`), and the build checks each file against the lock before it enters the image (SC-03). `/zethro/pool` holds the Zethro packages and, on a test image, the archives of `conf/upstream.zon` (02-base UP-04), with their lock and `SHA256SUMS`; `late.sh` copies it to `/var/lib/zethro/pool` and installs the Zethro packages it holds, and stage 2 installs from it after checking each file against the lock. A cell never downloads (09-testing sec. 3). V, D07.1: resolved per edition and per firmware by `apt-get -s --no-install-recommends install` against an empty dpkg status, with the packages of priority required and important, `linux-image-amd64` and the edition's lists, from the signed trixie index of `deb.debian.org` (13.7, `InRelease` of 2026-09-12, checked with `debian-archive-keyring`); the union of the two firmwares, less the netinst's packages at the same version: 175 for the server, 677 for the desktop, 679 in all, none of them on the netinst at another version. An entry only one edition needs carries `Edition: server` or `Edition: desktop` in the lock, and an image carries the entries of its edition and those of both. |
| IN-08 | Question 4 is Zethro's: `conf/preseed/encrypt.sh`, run by `partman/early_command`, loads the templates of `conf/preseed/zethro.templates` with `debconf-loadtemplate`, asks `zethro/encrypt` at critical priority and sets `partman-auto/method` to `crypto` (yes) or `lvm` (no), so the installer's own question of the partitioning method is never shown. V, E, D06.1: a preseed command runs under the installer's debconf frontend and can show a question; on the DVD installer the question appears under "Partition disks", before question 5. |
| IN-09 | Question 6 is Zethro's: `conf/preseed/sshkey.sh`, run by the late command after `late.sh`, asks `zethro/ssh-key`, a key pasted as one line; there is no URL (decision of the project owner, D06.1). An empty answer skips it. Any other answer passes `zethro-di sshkey` (IN-11) or is refused with `zethro/ssh-key-invalid` and asked again; the accepted line is written as the only line of `~/.ssh/authorized_keys` of the user of question 3, mode 0600 in a directory of mode 0700, both owned by the user. The allow-list: one line of printable ASCII at most 16 KiB; no `authorized_keys` options; the type one of `ssh-ed25519`, `sk-ssh-ed25519@openssh.com`, `ecdsa-sha2-nistp256`, `ecdsa-sha2-nistp384`, `ecdsa-sha2-nistp521`, `sk-ecdsa-sha2-nistp256@openssh.com`, `ssh-rsa`; the key Base64 that decodes to length-prefixed fields, every byte used, the first naming the same type, an Ed25519 key of 32 bytes and an RSA modulus of at least 2048 bits; a comment of at most 100 bytes of `[A-Za-z0-9@._+-]`, any other comment dropped. The tool writes the line it accepted, rebuilt from the decoded type and blob, never the input as given. |
| IN-10 | The question audit, test images only (decision of the project owner, D06.1): the test entry sets `DEBCONF_DEBUG=developer`, so the installer's debconf frontend logs its protocol. V, D06.1: cdebconf-udeb 0.280 writes that log to syslog whatever `DEBCONF_DEBUGFILE` names (its `debug_printf` opens the file and writes with `vsyslog`), one line per command, `debconf: --> INPUT critical passwd/username`, and the protocol carries every answer, the passphrase among them; save-logs 2.97 copies `/var/log/*` to `/var/log/installer/` of the installed system (`finish-install.d/94save-logs`). The test late command therefore runs, last, `zethro-di questions` on `/var/log/syslog`, the product preseed and the test preseed of the image. For each question the frontend was given at high or critical priority it prints on the console the answer's source: `product` (the product preseed names it), `question N` (a debconf name of question N of the table above, compiled into the tool), `test` (the test preseed names it: the cell's own conditions, such as `netcfg/get_nameservers` on a network without a name server) or `none`. It then writes `/var/log/syslog` back without the protocol lines logged so far, so the passphrase, which the installer clears from its database once used (V, `blockdev-keygen` of partman-crypto 134), reaches no disk (ST-06), and fails on `none`, which fails the cell. Names, not the frontend's replies, decide: the test entry runs at critical priority, so a high question the product leaves open is skipped there, not answered. Questions after the late command (the clock and the reboot note of `finish-install`) are outside it and preset by the product preseed. |
| IN-11 | `zethro-di`, from `tools/installer.zig`, is the Zig tool the installer's scripts call (STANDARD LG-02): a static binary at `/zethro/zethro-di` on the image, copied to `/tmp` and run from there in the installer, with two commands, `sshkey` (IN-09) and `questions` (IN-10). |
| IN-12 | The installer skin of 04-desktop sec. 2.1 reaches the graphical installer as a second initrd, `/install.amd/gtk/zethro-skin.cpio`, an uncompressed cpio archive (newc) that the graphical boot entries load after Debian's; its files replace the banner and the GTK theme files of Debian's initrd (V: the kernel unpacks the archives in order and a later file replaces an earlier one). Debian's initrd stays as it is (decision of the project owner, D06.1). The graphical entries pass `theme=dark`, the installer's dark variant, as Zethro's default is dark. |
| IN-13 | A question a package of the image asks during stage 1 at the installer's default priority is answered in the product preseed, so the graphical install asks the six questions alone (R-INST-01): `iperf3/start_daemon` false, the package's own default, which also keeps its daemon from listening (02-base PK-12, 07-security R-SEC-05). E, D08.2: the screenshot cell showed it; the question audit of IN-10 had not, since the test entry runs at `priority=critical` (builder decision, D08.2). |

## 3. Stage 2: `zethro-setup`

Runs as a systemd service on the first boot after stage 1, before the login screen appears,
with progress on the console and in `/var/log/zethro-setup.log`. It can be run again at any
time, and on any Debian 13 system (R-INST-04).

| Step | Does | Idempotence key |
|---|---|---|
| 1 `check` | Confirms Debian 13 amd64, network, disk space, the edition file | - |
| 2 `apt` | Adds the `zethro` repository and key; installs the edition list; purges packages not on the list that the previous Zethro release installed | Package state |
| 3 `upstream` | Installs the extras of 02-base sec. 3 by checksum | Version links |
| 4 `shell` | zsh as the default shell for the administrator and new users; the Zethro zsh configuration; the editors, Midnight Commander and git settings (05 sec. 2, 3) | Files under `/etc/zsh/`, `/etc/skel/` |
| 5 `network` | Netplan file, renderer by edition, SSH configuration, resolved, timesyncd (06) | Files under `/etc/netplan/`, `/etc/ssh/sshd_config.d/` |
| 6 `security` | nftables rules, AppArmor enforce, unattended-upgrades, sysctl, mount options, sudo (07) | Files under `/etc/nftables.d/`, `/etc/systemd/system/nftables.service.d/`, `/etc/sysctl.d/`, `/etc/sudoers.d/` |
| 7 `desktop` | Desktop edition only: theme, fonts, wallpaper, Xfce defaults, LightDM, Plymouth, GRUB theme (04) | Files under `/etc/xdg/zethro/`, `/etc/X11/Xsession.d/`, `/etc/lightdm/lightdm.conf.d/`, `/etc/default/grub.d/`, `/boot/grub/themes/zethro/`, `/usr/share/zethro/` |
| 8 `examples` | `/usr/share/zethro/examples` from the package `zethro-examples` (05 DV-01) | Package |
| 9 `verify` | Runs `zethro-doctor`; writes `/etc/zethro/stage` as `2` and the release version to `/etc/zethro/release` | Doctor result |

| # | Rule |
|---|---|
| ST-01 | Every step is a function in `tools/setup/steps/<name>.zig` with `check()` (is it already done) and `apply()`; `apply` runs only when `check` is false, so a repeated run changes nothing (R-INST-03). |
| ST-02 | A step is applied whole: configuration is written to a temporary file, validated by the tool that reads it (`netplan generate`, `nft -c`, `sshd -t`, `sysctl -p` dry run, `apparmor_parser -Q`), then moved into place. A validation failure leaves the previous file. |
| ST-03 | Files `zethro-setup` writes carry a header `# Managed by zethro-setup; rule <ID>; edit /etc/zethro/local/<name> instead`. A local override file, when present, is included after the managed one and never touched. |
| ST-04 | The tool takes no option that disables a security step. Relaxing a setting is done by the documented override of 07-security, after installation, by a person. |
| ST-05 | Network access is needed for steps 2 and 3. Without it the tool installs what the local pool holds, marks the rest pending, and finishes on the next run. |
| ST-06 | Logs contain no secrets: passphrases and keys are never echoed. |
| ST-07 | On UEFI, stage 2 sets `/etc/grub.d/25_bli` to mode 0644 with `dpkg-statoverride` and regenerates the GRUB configuration, so GRUB no longer asks for the `bli` module. Debian's signed GRUB 2.12-9 (13.0 to 13.7) does not contain `bli`, and under Secure Boot it refuses the unsigned `bli.mod`, printing `error: prohibited by secure boot policy.` at every boot (V, D01.2). `dpkg-statoverride` changes the mode without editing the package (CF-04). The rule is withdrawn when Debian's signed GRUB carries `bli`. |
| ST-08 | The tool is `/usr/sbin/zethro-setup` in the package `zethro-setup`, with the unit `zethro-setup.service`. The unit runs on boot before the login prompts (console, serial and display manager) while `/etc/zethro/edition` exists and `/var/lib/zethro/setup.done` does not; the tool writes that marker when every step passed, so stage 2 runs once and a person reruns it by hand. The log is `/var/log/zethro-setup.log`, mode 0640. On a system without an edition file, `zethro-setup --edition server` (or `desktop`) writes it first (R-INST-04). The edition lists are compiled into the tool (02-base PK-02); the `apt` step records what it installed in `/var/lib/zethro/packages.list`, which the next run's purge compares with the lists. ST-07 is the step `grub`, after `apt`. |
| ST-09 | Managed files of steps 2 and 5, each with its validator (ST-02): `/etc/apt/apt.conf.d/50-zethro-recommends` (PK-03; `apt-config dump` on the file); `/etc/zethro/debconf-selections` (07-security HD-12; `debconf-set-selections --checkonly`), given to `debconf-set-selections` before the step installs anything; `/etc/netplan/zethro.yaml` (06 sec. 2; `netplan generate` on a copy of the tree); `/etc/systemd/resolved.conf.d/50-zethro-dns.conf` (06 sec. 3; no validator, so a unit test parses it, STANDARD CF-02); `/etc/ssh/sshd_config.d/10-zethro.conf` (SS-01 to SS-05; `sshd -t`), `/etc/ssh/ssh_config.d/10-zethro.conf` (SS-03; `ssh -G`) and, on the server, `/etc/fail2ban/jail.d/zethro.conf` (SS-06, 07-security HD-13; no validator for a lone jail file, so a unit test parses it, CF-02). The local file of ST-03 sits beside the managed one as `90-local-<name>` and is read after it, so it wins; for sshd, which keeps the first value it reads (V, `sshd_config(5)`), the managed file includes `/etc/zethro/local/10-zethro.conf` before its own settings, with the same effect. |
| ST-10 | Managed files and actions of step 4 and of the firewall and updates part of step 6 (D02.2), validators in brackets: `/etc/zsh/zethro.zsh` and `/etc/zsh/zshrc.d/zethro-*.zsh` (05 SH-01; `zsh -n`); `/etc/skel/.zshrc`, also written for each administrator that has none (SH-01; `zsh -n`); `/etc/zethro/starship.toml` (05 sec. 1); the `DSHELL` line of `/etc/adduser.conf`, edited in place (STANDARD CF-04 exception), and the login shell of each administrator set to zsh (05 sec. 1); `/etc/nftables.d/zethro.nft` (07 sec. 2; `nft -c -f`) and the drop-in `/etc/systemd/system/nftables.service.d/zethro.conf` that loads it (07 sec. 2; a unit test), with `nftables.service` enabled; `/etc/apt/apt.conf.d/52-zethro-unattended-upgrades` (07 sec. 3; `apt-config dump`), sorted after Debian's `50unattended-upgrades` so that its cleared origin list stands; `/etc/needrestart/conf.d/50-zethro.conf` (07 sec. 3; `perl -c`). An administrator is a member of `sudo` with a user ID from 1000. |
| ST-11 | Managed files of step 7 for the layout (D03.1; 04 sec. 1.1), validators in brackets: `/etc/xdg/zethro/xfce4/panel/default.xml` and `/etc/xdg/zethro/xfce4/xfconf/xfce-perchannel-xml/{xfwm4,xfce4-keyboard-shortcuts,xfce4-desktop}.xml` (LY-01; a unit test: no XML checker is on the system); `/etc/X11/Xsession.d/56zethro-xdg` (LY-02; `sh -n`); `/etc/lightdm/lightdm.conf.d/50-zethro.conf` (LY-04; a unit test). On the server edition the step changes nothing. |
| ST-12 | Stage 2 never removes a package silently. The `apt` step installs with `--no-remove`, so an install apt could only complete by removing a package fails the step and names the package in the log; a purge of packages the lists no longer name (02-base PK-04) is simulated first and runs only when it removes exactly those packages. A removal is a failure to surface, never a side effect (V, D03.1: the server pool, installed on the desktop, would have removed 112 packages, Xfce among them). |
| ST-13 | Step 3 installs every archive of `conf/upstream.zon` whose edition is `both` or the system's (02-base UP-01, UP-04 to UP-06); with Lite XL, on the desktop, `/usr/local/share/applications/lite-xl.desktop` (a unit test) and `/etc/xdg/zethro/mimeapps.list`, which opens text files with it (05 sec. 2; a unit test). Step 4 adds the files of 05 sec. 2 and 3, validators in brackets: `/etc/profile.d/zethro.sh` (05 ED-04; `sh -n`); `/etc/skel/.nanorc` (ED-01; `nano` has no checker, a unit test); `/etc/skel/.config/micro/settings.json` and `colorschemes/zethro.micro` (ED-02; a unit test); `/etc/mc/skins/default.ini` (05 DV-05; a unit test); `/etc/gitconfig` (05 DV-04; `git config --file <candidate> --list`). The files of the skeleton are also written, without the header, for each administrator who has none, as `.zshrc` is. Step 8 confirms `zethro-examples` is installed and installs it from the pool when it is not; without the pool it stays pending (ST-05). |
| ST-14 | Managed files and actions of the hardening part of step 6 (D05.1; 07 sec. 4), validators in brackets: `/etc/sysctl.d/50-zethro-kernel.conf` and `50-zethro-net.conf` (a unit test; `systemd-sysctl` restarted); `/etc/modprobe.d/zethro-blacklist.conf` (a unit test); `/etc/systemd/coredump.conf.d/zethro.conf` and `/etc/security/limits.d/50-zethro-core.conf` (unit tests); `/etc/systemd/system/tmp.mount.d/zethro.conf` (`systemd-analyze verify` is not usable on a drop-in; a unit test); the two lines of `/etc/fstab` for `/dev/shm` and `/proc` (HD-07; `findmnt --verify --tab-file`), with the group `proc`; `/etc/sudoers.d/10-zethro`, mode 0440 (`visudo -cf`); `/etc/security/pwquality.conf.d/50-zethro.conf` and the profiles `/usr/share/pam-configs/zethro-*` (HD-08; unit tests), enabled by `pam-auth-update --enable`; the masks of 07 sec. 4 Services by edition. When it writes the mount files, the step also remounts `/tmp`, `/dev/shm` and `/proc` with their new options (`mount -o remount`), so they hold before the next boot (E, D05.1: the doctor of the same boot found the old options). |
| ST-15 | Managed files and actions of step 7 for the boot (D06.1; 04-desktop BT-03): `/etc/default/grub.d/zethro.cfg` (`sh -n`), which `update-grub` reads after Debian's `/etc/default/grub`, with the menu timeout of 3 s, the GRUB theme and `quiet splash` (decision of the project owner, D06.1); the GRUB theme copied byte for byte from `/usr/share/zethro/theme/grub/` of `zethro-theme` to `/boot/grub/themes/zethro/`, where GRUB reads it before any encrypted volume is open; the alternative `default.plymouth` set to `/usr/share/plymouth/themes/zethro/zethro.plymouth` with `update-alternatives`, Debian's way to name the boot splash theme without editing `/etc/plymouth/plymouthd.conf` (V, `plymouth-set-default-theme` of plymouth 24.004.60). When any of them changed, the step runs `update-initramfs -u` and `update-grub`. The Plymouth theme shows from the boot after stage 2, since stage 2 installs it. |

## 4. Live image, release 2.0

A live desktop image with Calamares, the Zethro theme and the same preseed values as
defaults. Specified when its increment starts.

## 5. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version |
| 2 | 2026-10-18 | Base image until D07.1; IN-05, IN-06; partitioning, mirror and package rows (D01.2) |
| 3 | 2026-10-18 | Boot loader per firmware; ST-07; serial console of test installs (D01.2) |
| 4 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). |
| 5 | 2026-10-18 | Owner answers to review round 1 (`evidence/docs-review-1.md` sec. 4). IN-01 sizes |
| 6 | 2026-10-18 | Pool of IN-07, by decision of the project owner (D02.1); Packages row |
| 7 | 2026-10-18 | ST-08, ST-09: paths, unit, managed files of D02.1; IN-06 test sudoers entry |
| 8 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). Step 9 names `/etc/zethro/release` |
| 9 | 2026-10-18 | Repository hygiene. Citations follow the new files |
| 10 | 2026-10-18 | IN-06 doctor in the test sudoers entry; IN-07 upstream archives; ST-10 (D02.2) |
| 11 | 2026-10-18 | Owner answers to D02.2: ST-10 ruleset file and unit drop-in; the `DSHELL` exception |
| 12 | 2026-10-18 | IN-06 test autologin on the desktop test image; step 7 paths; ST-11 (D03.1) |
| 13 | 2026-10-18 | ST-12: no silent removal (D03.1, by decision of the project owner); IN-07 pool per edition |
| 14 | 2026-10-23 | Steps 3, 4 and 8; ST-13 (D04.1) |
| 15 | 2026-10-23 | ST-14 (D05.1) |
| 16 | 2026-10-23 | ST-09: the debconf answers of step 2 (D05.1) |
| 17 | 2026-10-23 | ST-09: the fail2ban jail of step 5 (D05.1 decisions) |
| 18 | 2026-10-23 | Sec. 2: six questions in the installer's order with their debconf names; Encryption row; IN-01 sizes; IN-06 encryption and key of the test images; IN-08 to IN-12; ST-15 (D06.1 decisions) |
| 19 | 2026-10-24 | IN-05: `zethro-keyring` in stage 1; the test images' `zethro` source (D07.1) |
| 20 | 2026-10-28 | Sec. 1: the netinst of 13.7.0; IN-07: the pool in every image's package repository, stage 1 installs from it (D07.1 decisions) |
| 21 | 2026-10-29 | IN-06: the encryption of a test image by its variant (D08.1) |
| 22 | 2026-10-29 | IN-06: the `boot:` prompt of the test image on BIOS; the `screens` entry; IN-13, the iperf3 question (D08.2) |
