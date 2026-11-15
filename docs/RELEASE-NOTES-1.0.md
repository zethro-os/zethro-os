# Zethro OS 1.0 release notes

Release 1.0.2 of 1 December 2026, which follows 1.0.1, the first published release of Zethro OS 1.0.

## What Zethro OS is

Zethro OS is an operating system for desktops and servers, built on Debian Linux.
Debian stays underneath, unchanged: its kernel, its packages, its security updates.
Zethro OS adds a finished system on top: a desktop with its own look, a modern shell, the
tools a developer needs from the first boot, and security settings that are on before the
first login. Everything Zethro adds is free software under the Apache License 2.0, and every
Debian package keeps its own licence.

It comes in two editions, each an installer image:

| Edition | For |
|---|---|
| **Desktop** | A personal computer: the Xfce desktop with the Zethro theme, a web browser, files, an editor, an image viewer, a document reader |
| **Server** | A machine you reach over the network: no desktop, SSH by key, the firewall closed but for SSH |

Both run on 64-bit x86 computers, Intel processors since 2008 and AMD processors since 2011,
with UEFI (Secure Boot included) or a classic BIOS.

## What is in 1.0

**Installation in two stages.** Debian's own installer asks six questions: language and
place, keyboard, your user, whether to encrypt the disk, which disk (when there are several)
and, optionally, an SSH key. Everything else is answered for you. On the first boot the
Zethro setup finishes the system, then the login appears. The disk is encrypted by default.

**The desktop.** Xfce with the Zethro dark theme, icons, fonts, wallpaper, a themed boot and
login screen, and a layout that a mouse user finds familiar.

**The shell and the developer set.** zsh with suggestions, highlighting and a one-line
prompt that shows the user, the computer, the folder and the git branch; GCC, Python, Zig,
git, several editors, Midnight Commander, and the full set of network tools, the classic
ones included. Sample programs in C, Python and Zig build and run out of the box.

**Security from the first boot.** A closed firewall, SSH by key with modern algorithms and no
root login, AppArmor, hardened kernel and login settings, and repeated failed logins blocked.
Optional in a preseeded install: USBGuard, auditd with a baseline rule set and, on the server, a
strict profile that turns SSH off and lets nothing out but the updates.

**Updates and undo.** `sudo zethro-update` moves a system to the current release after
checking the Zethro repository's signature, and `sudo zethro-update --undo` goes back to the
Zethro packages it replaced. It is the only updater on the system, and it also installs
Debian's security updates. A new Debian point release is followed by a Zethro release.

**A system that explains itself.** `zethro-doctor` checks the system against what Zethro OS
promises and prints one line per check; `zethro why <file, package or port>` answers where a
part of the system comes from, as any user. Each command has a manual page (`man zethro`).

**Ready for the Zethro Core.** The server provides what the Zethro Core, the project's
runtime, needs: cgroups v2, Landlock, seccomp, user namespaces, nftables, the eBPF tool and
AppArmor, all checked by the doctor.

## From 1.0.0 to 1.0.1

1.0.0 was prepared and tagged but not published; installing it on real hardware found the
problems below, and 1.0.1 fixes them. If you never saw 1.0.0, read this section as what
1.0.1 adds.

- **Installing over Wi-Fi works.** A computer installed over a WPA network keeps its
  network after the first boot; before, the setup stopped at the network.
- **Hardening never waits on the network.** The firewall and the hardening are in place
  before the network is set up, and a step that fails no longer stops the steps after it;
  the setup reports what failed at the end and tries again at the next boot.
- **The system names itself.** It reports itself as Zethro OS on Debian Linux to
  programs, at the console and at login, and in the boot menu; on UEFI its boot entry is
  "Zethro OS" and comes first, so the computer starts it rather than another system on the
  disk. Debian's codename stays, so Debian's tools and updates keep working.
- **`zethro why`** is new; so are the manual pages and `--help` for every Zethro command.
  `zethro-doctor` and `zethro` are now on every user's path, and the commands that need
  root say how to run them.
- **Updates say why they stopped.** When the Zethro repository cannot be reached,
  `zethro-update` says so and exits with status 4, so you can simply try again later; when
  its signature does not hold, it says that instead, exits with status 1, and installs
  nothing.
- **Custom partitioning.** A boot menu entry leaves the disk to you, guided or manual,
  encrypted or not. Release 1.0.2 changes how it works.
- **fastfetch** shows the Zethro mark next to the system's details.
- **Authorship.** Every Zethro file names its author and licence.

## From 1.0.1 to 1.0.2

**A shorter boot menu.** Each image now shows two entries for its own edition, the install and
custom partitioning. Accessibility stays on the keys of the first screen.

**A disk question you can read.** Every disk is listed with its model, its bus and its size, and
the installation medium is left out, so you can tell the disks apart before you choose.

**Nothing written before the last question.** Encryption, the disk, the passphrase and the SSH
key are all settled before the installer writes to a disk.

**Go Back goes back.** In Zethro's questions it returns to the question before.

**The installer uses the Zethro name.** Its main menu title and the label of the installation
medium both say Zethro OS.

**Custom partitioning is the partitioner.** After the questions the partitioner opens with the
disk as it is. Every partition is listed, nothing is proposed, nothing is written and no
passphrase is asked until you act. You can choose guided partitioning of the largest free
space, which makes Zethro's own layout there and leaves your partitions alone, or you can build
every partition by hand. The passphrase comes at the encrypted volumes step, when the partition
table is first written. Go Back and Escape work as they do in Debian's installer.

**A shorter country list.** The country screen offers the United States, Romania, Switzerland and
the countries of Europe by name, and every other country under one more choice.

**The computer starts Zethro.** The boot order is built from the entries that exist, Zethro
first. When the firmware may start another disk, the installer's last screen says where to look.

**A quieter first boot.** The setup finishes behind a login screen that shows a progress line,
the console stays clean, and the firewall's drops go to the journal alone.

**A tidier desktop.** The menu button carries the Zethro mark, the Bluetooth applet is out of the
session and its service no longer starts at boot, and the reboot notice is gone from the panel.
The login screen's own session ends once yours is up, so it holds no memory.
A desktop that already has a user keeps Xfce's icon on the menu button until that user's panel
configuration is reset (`xfce4-panel --quit`, remove `~/.config/xfce4/xfconf/xfce-perchannel-xml/
xfce4-panel.xml`, log in again); a new user gets the Zethro icon.

**One updater.** Debian's automatic updater is gone from both editions and its timers are masked,
which leaves `zethro-update` as the only thing that updates the system. Nothing changes under you
until you run it, so run it to get security updates.

**A faster doctor that says more.** The doctor reports packages waiting to be installed and checks
that `zethro-update` is the only updater. The sample programs moved behind `--full`, which keeps
the everyday run short. An update also installs a Zethro package that is new to the release.

**The admin tools on your path.** `/usr/sbin` is now in every user's `PATH`.

**A verifier that needs nothing else.** `zethro-verify` checks a release without GnuPG. It comes
with both editions and is published beside the images, covered by the same signature.

**Upgrades tested end to end.** Every candidate release is now upgraded from a real 1.0.1 install.
The answers given at install, your local settings and the firewall files must come through
unchanged, and the doctor must pass afterwards.

**Help has a front door.** The repository has issue forms for install problems, problems on a
running system and security reports, along with support, contributing and conduct documents.

## Known limitations

- **Memory and disk.** The editions are tested with 2 GiB of memory for the server and 8 GiB
  for the desktop; an installed server uses under 2.5 GiB of disk, a desktop under 6 GiB.
  The installer uses the whole disk unless you choose custom partitioning.
- **Wi-Fi during installation** is carried over for WPA and WPA2 with a passphrase. An open
  or WEP network is not carried over: the setup reports the network step as failed, the
  rest of the system is still installed and hardened, and the network can be set up
  afterwards (administrator guide, "Network").
- **Custom partitioning** is tested on the server edition with UEFI, through the guided and
  the by hand paths. Other combinations are not installed by the tests.
- **Language.** Debian's installer speaks your language; Zethro's own questions and
  messages are in English.
- **No live image yet.** A live desktop with a graphical installer, the Zethro Core
  preinstalled and tuned kernels are planned for release 2.0.
- **One download location.** The images and the package repository are served from
  `https://repo.zethro.pro/`; there is no mirror for 1.0.

## Verifying a download

Each release publishes, next to its two images, `SHA256SUMS` (the checksums), its signature
`SHA256SUMS.sig`, and the release key `zethro-archive-keyring.pgp`. They are in
`https://repo.zethro.pro/images/<release>/`, with `zethro-verify`, which does the same checks
without GnuPG (`man zethro-verify`).

First check that the key is Zethro's. Its fingerprint is:

```
2E86 F711 F756 5CB0 0606  2096 8986 AD05 4C01 3545
```

```
$ gpg --show-keys zethro-archive-keyring.pgp
```

must print that fingerprint, without the spaces. Then check the signature, then the image:

```
$ gpgv --keyring ./zethro-archive-keyring.pgp SHA256SUMS.sig SHA256SUMS
$ sha256sum --check --ignore-missing SHA256SUMS
```

The first must say `Good signature from "Zethro Release <release@zethro.pro>"`, the second
`OK` for the image you downloaded. An installed system checks every Zethro package against
the same key before it installs it.

## Reporting a problem

- **Help and bugs:** write to `support_os@zethro.pro` with the release (`cat
  /etc/zethro/release`), the edition, what you did and what you saw; the failing lines of
  `sudo zethro-doctor` help most.
- **A security weakness:** write to `security@zethro.pro` instead, and please give the
  project time to publish a fix before you publish the weakness (`SECURITY.md`).
- **A weakness in a Debian package** is Debian's: report it to Debian's security team.

## Licence and names

Zethro OS's own files are under the Apache License 2.0 (`LICENSE`, `NOTICE`); the artwork
has its own terms (`theme/LICENSES`). The names Zethro, Zethro OS and Zethro Core and the
marks belong to the holder named in `NOTICE` and are not covered by the licence;
`docs/TRADEMARK.md` says how they may be used.
