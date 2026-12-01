# 09 Testing

Specification chapter 9. Revision 55, 2026-11-14. Depends on: 01-overview, 03-installer,
08-pipeline.

## 1. Kinds of test

| Kind | What | Where | Runs in |
|---|---|---|---|
| Unit (U) | Zig tools: setup steps against a fake root, doctor checks against recorded system state, package list parser, preseed recipe sizes, design sheet to theme generator | `test` blocks | `zig build test` |
| Validation | Every configuration file checked by its consumer: `netplan generate`, `nft -c`, `sshd -t`, `sysctl` dry run, `apparmor_parser -Q`, `debconf-set-selections --checkonly` | `zig build check` | Build machine |
| Install (T) | The image installs unattended in QEMU, boots, the doctor passes, the expectation file matches | `tests/matrix/` | `check` (quick), `matrix` (full) |
| Audit (A) | Lynis on the installed system; score and warnings compared with `tests/lynis-accepted.list` | Matrix | `matrix` |
| Screens | Screenshots of login, desktop, terminal, files, settings from QEMU; a person compares at release | Matrix | `matrix` |
| Hardware (H) | The checklist of section 4 on three physical machines | `tests/hardware.md` | By hand per release |
| Update | A system installed from the previous release runs `zethro-update` and passes the doctor | Matrix | `matrix` |

## 2. Matrix

| Axis | Values |
|---|---|
| Firmware | UEFI (OVMF, Secure Boot on), BIOS |
| Edition | desktop, server |
| Memory | 2 GiB; 8 GiB; every cell with 4 CPUs (MX-07; decision of the project owner, D08.1) |
| Encryption | on, off |
| Network | DHCP; static through netplan |
| Update path | fresh; from the previous release |

Quick matrix for `check`: UEFI server 2 GiB encrypted DHCP fresh,
`uefi-server-2g-encrypted-dhcp-fresh`; BIOS desktop 8 GiB plain static fresh,
`bios-desktop-8g-plain-static-fresh` (MX-08); from D07.2 the update cell
`uefi-server-2g-encrypted-dhcp-update` (MX-10); 4 CPUs each (MX-07). Full matrix nightly
(MX-15): every fresh combination of the axes but a desktop at 2 GiB, 24 cells, and the
cells "from the previous release" that the previous tag's two test images make (MX-12): the
server at 2 and 8 GiB, encrypted, DHCP, and the desktop at 8 GiB, plain, static, on both
firmwares, 6 cells; 30 cells (decision of the project owner, D08.1, in place of an exclusion
of static networks from the previous release). From D08.2 the nightly run also takes the two
screenshot cells of MX-16, `uefi-server-2g-plain-dhcp-screens` and
`bios-server-2g-plain-dhcp-screens`, which the 30 do not count (builder decision, D08.2,
owner to confirm). From D10.1 it also takes the third screenshot cell,
`uefi-desktop-8g-plain-dhcp-screens`, and the options cell of MX-17,
`uefi-server-8g-plain-dhcp-options`: 34 cells a night. From D10.10 the quick matrix also
takes the four entries of 03-installer sec. 1: the screenshot cells
`uefi-server-2g-plain-dhcp-screens` and `uefi-desktop-8g-plain-dhcp-screens`, for the disk
question of the plain entries, and the custom cells `uefi-server-2g-plain-dhcp-custom` and
`uefi-desktop-8g-plain-dhcp-custom` of MX-16, for the partition menu of the custom
partitioning entries; the nightly run takes the custom cells too, and the two keep cells of
MX-20: 38 cells a night (decisions of the project owner, D10.10, D10.17). From D10.18 the
nightly run also takes the two language cells of MX-21: 40 cells a night (decision of the
project owner, D10.18). From D10.20 it also takes the hand cell of MX-20: 41 cells a night
(decision of the project owner, D10.20). From H-43 also the back cell of MX-20: 42 a night.

| # | Rule |
|---|---|
| MX-01 | The cell count stated here and the cells of `tools/cells.zig` agree, and every cell has its expectation file and no file is without a cell; the lint checks both. `zig build matrix-list` prints the cells, one per line. |
| MX-02 | A cell never reaches the network (03-installer IN-07): the runner logs every socket the emulator opens while the cell runs, and a socket on a non-loopback address fails the cell (decision of the project owner, D03.1). From D08.1 the runner looks each second at the emulator's sockets (`/proc/<pid>/fd` against `/proc/net/tcp`, `tcp6`, `udp` and `udp6`), writes each new one to `zig-out/test/<cell>.sockets.txt`, and fails the cell on a socket whose local address is not loopback or whose remote address is neither loopback nor unspecified. |
| MX-03 | A setting that trades durability for speed applies only to files the runner creates and deletes within one run: the cell's disk. Images, the pool, the cache and the repository are written with a flush, as before; a host crash during a run costs one rerun and nothing else (decision of the project owner, runner speed task). |
| MX-04 | The audit of 07 HD-03 is the check `lynis`: the test sudoers entry also allows `/usr/sbin/lynis` on a test image; the cell runs `lynis audit system --quick` and prints the hardening index and every warning that `tests/lynis-accepted.list` does not name, with a reason, one per line `ID  # reason`; the list is compiled into the runner's command, so the command stays a constant. The check fails below an index of 80 or on a warning not in the list. |
| MX-05 | Every cell audits the installer's questions (03-installer IN-10): its file expects the line `zethro-di: questions:` that the test late command prints and forbids `: none`, a question no preseed answers. |
| MX-06 | The install time of R-INST-07 is measured in every cell: the runner writes to the log, when a console expectation is met, the seconds since the emulator started (`--- at N s: TEXT`). Stage 1 runs from the start to the installer's reboot (`reboot: Restarting system`), stage 2 from that reboot to `zethro-setup: done`, the installed system's boot included. A cell's figures are QEMU's on the build machine; the reference box (R-BASE-04) is measured by the project owner. |
| MX-07 | The runner gives each cell 4 virtual CPUs, and at most four cells run at once (decision of the project owner, D10.4; three until D10.4, D06.2). Each cell claims memory: its guest's memory, its edition's disk limit of R-BASE-03 for its disk on the run tmpfs (E, D10.1 run 4: 2088 to 2128 MiB used by a server, 3975 to 4033 MiB by a desktop), and 1024 MiB for the emulator, declared as the `max_rss` of the cell's step; the build runner starts a cell only when the claims of the steps running leave room for it within the build's memory, by default the machine's (`zig build --maxrss`), so four 8 GiB desktops wait for one another on a smaller machine rather than exhaust it. The run tmpfs is 32 GiB (`tests/matrix/README.md`). The evidence of the increment that changes the runner's CPUs or concurrency gives the quick and the full matrix's wall time, the load before and after, and each cell's seconds before and after. The CPU axis above is the full matrix's (release 0.8 of REQUIREMENTS sec. 3) and is settled with D08.1. |
| MX-08 | A static cell installs with a fixed address on QEMU's user network (10.0.2.0/24, gateway 10.0.2.2, whose DHCP hands out 10.0.2.15): its test image answers the installer's network questions with 10.0.2.20/24, gateway 10.0.2.2 and the name server 127.0.0.1, so a cell whose SSH reaches it proves the address is the static one. Nothing answers on 127.0.0.1 port 53, in the installer or in the installed system, whose stub resolver listens on 127.0.0.53, so a lookup fails at once as on a DHCP cell and nothing leaves the guest (IN-07). A blank answer does not work: on the static path netcfg 1.197 takes the gateway as the name server, the restricted network drops the queries, and each lookup of the mirror by `finish-install` and by stage 2 waits about 20 s (E, D06.2: stage 1 290 s instead of 153 s). The runner forwards the cell's SSH port to that address (`--guest`). The address reaches the netplan file through NP-01 (06-network), and the doctor reads it back (06 NP-03). |
| MX-09 | Every quick cell verifies the `zethro` repository (08-pipeline RP-02, R-PIPE-04): QEMU forwards `10.0.2.100:80` of the guest's network to the runner's file server (`guestfwd`, a command per connection), which serves `zig-out/test-repo`, the repository of RP-05 built with the test key and the test `zethro-keyring`, to the guest alone, by an allow-listed path in which a `%XX` standing for an allowed character other than `/` is decoded first (E, D07.2: apt writes `+` as `%2b`); the test images' `zethro` source names `http://10.0.2.100/`. The check `ssh repo` runs `apt-get update` on that source alone through the test sudoers entry, then `apt-cache policy zethro-keyring`; the cell expects the `InRelease` fetched and the source in the policy, and forbids `NO_PUBKEY` and `not signed` (decision of the project owner, D07.1). |
| MX-10 | The update cell `uefi-server-2g-encrypted-dhcp-update` installs the server test image as `uefi-server-2g-encrypted-dhcp-fresh` does and, after stage 2, updates it with `zethro-update` to the test version of the same tree, `<version>+t1`, which the runner's file server holds beside the image's own (08-pipeline RP-07, ZU-01 to ZU-07); then the doctor; then `zethro-update --undo`, back to the image's Zethro packages; then the doctor again. The checks `update`, `undo` and `versions` (each `zethro-*` package with its version, then the release file) run through the test sudoers entry. It is the third cell of the quick matrix (MX-07). The cell "from the previous release" of the matrix's update axis starts at D08.1, from the first tag that carries `zethro-update` (decision of the project owner, D07.2). |
| MX-11 | A cell is named `<firmware>-<edition>-<memory>-<encrypted or plain>-<dhcp or static>-<path>`, the path `fresh`, `previous`, `update` (MX-10), `screens` (MX-16) or `options` (MX-17), as `uefi-server-2g-encrypted-dhcp-fresh`; `tools/cells.zig` holds them, the quick and the full matrix (decision of the project owner, D08.1). From D10.10 also the path `custom` (MX-16), from D10.17 the path `keep` (MX-20), from D10.18 the path `language` (MX-21), from D10.20 the path `hand` (MX-20), from H-43 the path `back` (MX-20). |
| MX-12 | The previous release is the tag of `conf/matrix.zon`, from D08.1 `v0.7.0`, the first that carries `zethro-update`. Its tree is exported with `git archive` into `<cache>/previous/src` and built there with its own `zig build image -Dtest=true`, its date the tag's commit date as `SOURCE_DATE_EPOCH`, into `<cache>/previous`, which shares the cache's `fetch` and `archive`; the build keeps its own per-build test key. The repository of these cells, `zig-out/previous-repo`, holds the current release's packages, its keyring carrying that key, beside the previous release's, signed with that key: the release key stays from release to release (08-pipeline PB-04). From D10.1 it also holds the Debian packages of this tree's `pool.lock` that the previous release's lock lacks, copied from the cache's pool, since a system that updates fetches what the lists added from Debian's mirror, which a cell cannot reach (E, D10.1: `bpftool`, new in 1.0, failed the update of every cell from `v0.7.0`; builder decision, D10.1, owner to confirm). A cell installs the previous image; after its stage 2, `update` to the current release, `versions`, `doctor`, `undo`, `versions` (decision of the project owner, D07.2). Until the previous release is at least `v0.8.0`, the cells stop before `undo`: the undo ends in the previous release's doctor, which judges the memory on any machine and right after apt, so its verdict depends on the moment (E, D08.1: 382 and 400 MiB on the 2 GiB server after the undo, 384 the limit); the undo is checked by the update cell in every `zig build check` (MX-10) (builder decision, D08.1, owner to confirm). From D10.15 the previous release is `v1.0.1`, the release whose test images the cells install, and since the tree's version is the tag's, the previous repository holds the tree's packages at the test version `<version>+t1`, its keyring of the previous release's test key at that version too, so that apt has something newer to install; the update goes to `<version>+t1` as in MX-10; the build of a tag from 1.0 pins the published release key, so `zig build matrix` takes `-Drelease-key=<its public half>` (builder decisions, D10.15, owner to confirm). The cells' stage 2 and login lines are those of the fresh cells. |
| MX-13 | A test image is built per variant, encryption on or off and DHCP or a static address (MX-08): `zethro-os-<version>-<edition>-amd64-test-<encrypted or plain>-<dhcp or static>.iso`, its stage tree and test key named the same. The quick matrix builds the two its cells use, the full matrix the eight (decision of the project owner, D08.1), and from D10.1 the nightly run a ninth, the server's plain DHCP variant with the security options, `-test-plain-dhcp-options` (MX-17). From D10.10 the quick matrix builds four, the server's and the desktop's plain DHCP variants for its screenshot and custom cells (MX-16). |
| MX-14 | A UEFI cell reboots after stage 2 (decision of the project owner, D02.1): the directive `reboot`, after `end`, resets the guest over QMP and opens a second console phase, which `unlock` and `end` close as the first. An `allow` holds for the boot it is written in, those before `reboot` for the first, those after it for the second; a `forbid` holds for the whole run. So the line `error: prohibited by secure boot policy.` of Debian's `25_bli`, allowed on the first boot, fails the second under the built-in forbid `error:`, since stage 2 has removed it (03-installer ST-07). A file has at most one `reboot`. |
| MX-15 | `zig build matrix -Dcache=<dir>` builds the nine test images, the previous release's two, the test and previous repositories, and runs the 30 cells, then the screenshot cells of MX-16 and the options cell of MX-17, three at a time (MX-07); each writes `zig-out/matrix/<cell>.result` and goes on whatever the others do. Then it writes `zig-out/matrix/report.md`: the commit, the date, one line per cell, `ok` or `FAIL`, its name, its seconds and its first failure, and the totals; and fails when a cell failed. `conf/host/zethro-matrix.service` and `zethro-matrix.timer` run it nightly on the build host, which the project owner enables (`docs/guides/admin.md`; decision of the project owner, D08.1). |
| MX-16 | A screenshot cell (04-desktop ID-03) installs nothing to the end: it boots the plain DHCP test image of its edition, the server's on each firmware and from D10.1 the desktop's on UEFI, chooses its entry 1, `screens`, the graphical installer with the installer skin (03-installer IN-06, IN-12), whose preseed answers every question but the language with its location and the disk, with a second empty disk on the run tmpfs (`--disks 2`, MX-03) so that the installer asks for the disk, and drives it with `sendkey` after `sleep`, since the graphical installer writes nothing to the serial line (E, D08.2: typed through the six questions, keys pressed while a screen loads were lost). On UEFI it saves the image's boot menu, which a test image's GRUB draws on the screen with the image's theme as well as on the serial line (03-installer IN-06), under Secure Boot (04 BT-02), then presses `down` and `ret`; on BIOS it types `entry1` at isolinux's `boot:` prompt (03-installer IN-06). It saves the screens of the language, the disk and the progress, then ends; from D10.1 the disk follows the location at once, since the product preseed answers the guided method on several disks (03-installer IN-08), so the screen after the location is the disk's, and a person sees that no seventh question came (decision of the project owner, D10); its screens are compared with the previous release's by a person at each release, as those of 04 LK-06 (builder decision, D08.2, owner to confirm). From D10.10 the screen of the disk is that of question 5, Zethro's, which lists the units with model, bus and size under its one line (03-installer IN-17), and a custom cell, `<firmware>-<edition>-<memory>-plain-dhcp-custom`, boots the same image with two disks, chooses its entry 2, `custom screens` (03-installer IN-06, IN-18), saves the language, then, question 4 answered yes by its preseed, the partitioner on the disks as they are (IN-18, `partitioner`), and ends; a person checks the screens as those of the screenshot cells. The custom cells are the server's on UEFI at 2 GiB and the desktop's on UEFI at 8 GiB (decision of the project owner, D10.10). |
| MX-17 | The options cell `uefi-server-8g-plain-dhcp-options` (R-SEC-10, R-RT-01) installs the ninth test image of MX-13, whose test preseed answers the question of 03-installer IN-14 with `usbguard`, `auditd` and `strict`, through the same unattended test entry as the other cells. Its machine has a USB controller, QEMU's `qemu-xhci`, so USBGuard has a bus to guard and its daemon runs (03 ST-16; E, D10.1 run 4: on the q35 machine without one the daemon could not start). The strict profile turns SSH off, so the cell has no SSH phase: it reads stage 2 on the console, the step `options` applied, then the doctor's lines, which the image's `zethro-test-doctor.service` writes to the console after stage 2 (IN-06): R-SEC-10 for each option, R-RT-01, and no `FAIL`; then the login prompt. At 8 GiB, so R-BASE-03 does not judge the memory of packages the default install does not carry (builder decision, D10.1, owner to confirm). The desktop's options, USBGuard and auditd alone, run the same code and have no cell of their own. |
| MX-18 | The boot order after a real reboot (R-INST-02, 03-installer ST-18; decision of the project owner, D10.12 item 2; E, the test host: the firmware rewrote `BootOrder` at each boot, and the entry first at the end of stage 2 was not first at the next boot). Every UEFI fresh cell, after the reboot of its part `reboot-plain` or `reboot-encrypted`, includes the part `reboot-efi`: `ssh doctor` again, which reads `efibootmgr` on the booted system, and `expect ok   R-INST-02 UEFI: the entry Zethro OS first in BootOrder`. The skips of R-BASE-03 the cell's first doctor run allows (the memory not judged at 8 GiB, no session yet on a desktop that has just rebooted) are allowed again. QEMU's firmware keeps `BootOrder`, so the cell proves that the order stage 2 made survives a boot and that the doctor sees it, not the behaviour of another firmware, which the hardware checklist H1 checks on the machines that rewrite it (`evidence/D10.12.md`). |
| MX-19 | The cell `uefi-server-2g-encrypted-dhcp-previous` proves that an upgrade keeps what the owner set (D10.15). Before the update the check `keep save` writes, to the test user's home, the SHA-256 digest and the path of each file that holds the owner's answers of the install (`/etc/hostname`, `/etc/zethro/options` when present, the test user's `authorized_keys`), of each file under `/etc/zethro/local`, and of the firewall's files (`/etc/nftables.conf` and `/etc/nftables.d/*`, 07-security FW-01); after the update `keep verify` checks that list with `sha256sum -c`, prints `keep: N files unchanged` and fails on a change, a missing file or an empty list. The checks read what the test user may read; the live ruleset is judged by the doctor, whose check R-SEC-01 fails when the loaded ruleset differs from the managed files (07 FW-03), and a `FAIL` ends the cell. A 1.0.1 test image cannot be given a local file of its own, its sudoers entry being the tag's, so the cell keeps those files stage 2 and the install wrote. The doctor run on the system after its reboot (the doctor measures nothing idle until the boot after an update, 08 ZU-05) expects the lines of the fresh cell `uefi-server-2g-encrypted-dhcp-fresh`, those of `doctor`, `memory`, `doctor-server` and `doctor-end`, so its result is the current release's, never the previous's; `tools/upgrade_test.zig` fails when the two lists differ (builder decisions, D10.15, owner to confirm). |
| MX-20 | The keep cells `uefi-server-2g-encrypted-dhcp-keep` and `uefi-server-2g-plain-dhcp-keep` (03-installer IN-18; decision of the project owner, D10.17, H-31) and from D10.20 the hand cell `uefi-server-2g-encrypted-dhcp-hand` and from H-43 the back cell `uefi-server-2g-encrypted-dhcp-back` install the fresh cells' test image of that variant, with its menu's fourth entry, the custom partitioning test entry, onto a 40 GiB disk made before the install by `tools/layout.zig`: a recovery partition of 512 MiB, an EFI system partition of 100 MiB (FAT32, a fixed volume id), an NTFS-typed partition of 2 GiB, a gap of about 37 GiB, a second recovery partition of 512 MiB at the end. The cell chooses the entry by `sendkey` in GRUB's menu, then the directive `follow` starts a second console phase without a reset (the partitioner, the install, the unlock, stage 2, the login). The cell drives the partitioner on the serial console with `answer` lines (sec. 3), each waiting for the numbered row it answers, so a row out of place stops the cell: the menu's seventeen rows are the proof that the disk is as it is and nothing is proposed (H-38). A keep cell takes `Guided partitioning`, its largest free space choice, the summary and Debian's confirmation; the encrypted cell types the passphrase where partman-crypto asks it. The hand cell proves H-40 first: `Manual`, `Finish` with no root file system, back at the menu from the error, no loop, `Go Back` to the main menu and `Partition disks` again. Then it makes, step by step, an EFI system partition of 1 GB (H-43), `/boot` and a partition for encryption, the table first written at `Configure encrypted volumes` and the passphrase asked there, then in the volume a volume group `zethro` with swap and `/`, and finishes; the install completes and boots. The back cell makes `/boot` and the encrypted volume with its volume group and no EFI system partition, answers no to going back, sees GRUB fail after the base system, chooses `Partition disks` from the main menu, adds an EFI system partition of 1 GB and finishes; GRUB installs and the system boots to the passphrase (H-43); the custom test image prints the question audit without stopping on it, so each cell judges it by `forbid : none`, and the back cell alone allows the audit's two lines of GRUB's failure screen and the main menu's (03-installer IN-10; builder decision, H-43). The custom test image prints the mounts below `/target` on the console in its late command, as `grub-install` left them, and both cells expect `/target/dev`, `/target/boot` and `/target/boot/efi` there; the back cell's check `tables` reads crypttab and fstab: one line per encrypted volume, none repeated, no mount point twice (H-43). Then the check `layout` runs on the host: the disk is copied out with `qemu-img convert -U` and the four partitions are checked, each by the SHA-256 of its whole content and by its 128-byte table entry, byte equal before and after in both copies of the table, so type, flags, GUIDs, bounds and name (decision of the project owner, D10.20; both dumps in the report), the EFI system partition among them, since the install makes an EFI system partition of its own; every new partition must lie inside the gap, and exactly one of them must be an EFI system partition. The check `swap` lists `/proc/swaps` of the installed system, 2 GiB (about 2097000 KiB), a partition in the plain layout and a logical volume in the encrypted one. The doctor and the second boot run as in the fresh cells. The tables before and after are kept in `zig-out/matrix/<cell>.layout.txt`. The data of the cell's disk is a pattern in the first MiB of a partition and zeros after it, so the disk stays sparse; the build host needs `mkfs.vfat` (dosfstools) and `qemu-img`. |
| MX-21 | A language cell proves the screens no other cell judges (E, H2, D10.18: the screenshot cells of MX-16 pressed through a broken country screen and passed, since a screenshot is for a person). `uefi-server-2g-plain-dhcp-language` and `uefi-desktop-8g-plain-dhcp-language` boot the plain DHCP test image of their edition, one disk, and choose the entry `language screens` (03-installer IN-06): the graphical frontend, driven by keys after timed waits, which takes English, then United States, the defaults. Every other question has its test answer; the cell then follows the fresh cell of its edition from stage 2 to its last line. The verdict is the serial line: a screen that does not take its key leaves the installer short of the install, stage 2 never comes, and the cell fails at its deadline. The installer itself writes nothing to the serial line in this entry, so the audit of IN-10 and the lines of `install.part` are not in these cells. The screens are saved as well, `language` and `location` (decision of the project owner, D10.18). |

Known gaps, by decision of the project owner in D01.2: the quick matrix is UEFI server and
BIOS server, plain disk, DHCP, fresh. Encrypted cells enter with D06.1, which verifies the
encryption path (an encrypted disk asks its passphrase at every boot): from D06.1 the server
test image installs encrypted and the desktop test image plain (03-installer IN-06), so the
quick UEFI cell is `uefi-server-2g-encrypted-dhcp-fresh`, and `bios-server-fresh` of the full matrix
becomes `bios-server-encrypted-fresh`; per-cell encryption arrives with the full matrix
(D08.1). From D03.1 the BIOS cell is the desktop edition, `bios-desktop-fresh`, on DHCP; from
D06.2 it installs with the static address of MX-08, `bios-desktop-8g-plain-static-fresh`;
`bios-server-fresh` stays for the full matrix of D08.1.
R-BASE-03 is measured on the smallest matrix cell of the edition: 2 GiB for the server, 8
GiB for the desktop, which has no 2 GiB cell. Until D02.2 brings `zethro-doctor`, the SSH
phase of a cell reads the edition and stage files instead of running the doctor, and from
D02.1 runs `zethro-setup` a second time (`ssh setup`), which must report no change. From the
runner speed task both quick cells have 8 CPUs, from D06.2 4 (MX-07); the server cell keeps
2 GiB, its edition's smallest (decision of the project owner). From D05.1 both quick cells
end with the audit (`ssh lynis`, MX-04).

## 3. Expectation files

One per cell, under `tests/matrix/`, in the format defined below, matched
against the serial console of the installer and the first boot, then against the doctor's
output over SSH. Every keyword matches a line containing the text, as a plain substring; none
matches an exact line or a pattern. The keywords:

- `expect TEXT`: a line containing TEXT must appear, after the line that met the previous one.
- `end TEXT`: the line containing TEXT ends the console phase as a pass.
- `answer TEXT => REPLY`: as `expect`; when met, the runner types REPLY and a newline on the
  serial console; REPLY may be empty, the installer's default taken, and is logged. From
  D10.20 (MX-20): the text frontend prints a menu as one line, so one `answer` stands for one
  screen.
- `forbid TEXT`: a line containing TEXT fails the run (plain substring, no patterns).
- `allow TEXT`: a line containing TEXT is exempt from every forbid; a comment gives the reason.
- `timeout N`: seconds before the cell fails.
- `include NAME`: the lines of `tests/matrix/parts/NAME.part` in its place, NAME of `a-z`,
  `0-9` and `-`; a part includes nothing (MX-01, from D08.1).
- `@VERSION@`, anywhere in a line: the version of `build.zig.zon`, which the runner is given
  as `--version` and puts in its place after the includes, so a point release changes no
  test file (08-pipeline RL-10, from D10.2).
- `reboot`: after `end`, between SSH phases: resets the guest and opens the second console
  phase (MX-14).
- `sleep N`: after `end`, between phases: waits N seconds, 1 to 600, for a screen that writes
  nothing to the serial line (MX-16, from D08.2).
- `follow`: after `end` and the keys that chose a boot entry: opens a console phase without a
  reset, which `expect`, `unlock` and `end` lines then fill as after `reboot`; once, before
  any `reboot` (MX-20, D10.17). `ssh layout` is its host-side check: no SSH, the disk read
  and compared (MX-20).
- `unlock TEXT`: as `expect`; when the line is met, the runner types the cell's passphrase and
  Enter on the serial console (03-installer IN-06). The passphrase comes from the file the
  cell names, is never written to the log, and a cell without one cannot run a file that
  has `unlock`.

After `end`, the SSH phases and screenshots, in the order written: `ssh CHECK` runs one
fixed command over SSH, and the `expect` lines that follow match its output; `screendump
NAME` saves the guest's screen over QMP as `zig-out/test/<cell>-NAME.png`. The fixed
commands are `doctor` (stage 2 again, then the doctor; its exit 2, warnings only, passes, H-41),
`why`, which asks `zethro why` (05 ZW-01) for each file a package `zethro-*` ships and each
file stage 2 wrote that the test user reads, prints `why: <n> files, <m> unanswered` and fails
on any (why-check; the quick matrix's server and desktop cells), `setup` and `stage` (sec. 2),
`greeter`, which waits until LightDM's greeter runs, and `session`, which waits at most 30
seconds, LightDM's autologin delay of 03 IN-06, until the test user's graphical session runs
and then leaves it idle for 60 seconds (04 sec. 4), both looking each second, and
`locked`, which shows the test user's binding of Super+L (`xfconf-query`) and waits until
LightDM's greeter runs again beside that session, the sign of a locked screen; the cell
presses the key itself with `sendkey` before it; and the screens of 04 LK-06, `terminal`,
`files` and `settings`, which close the others, open that application in the session and
wait for it (`terminal` first prints the GTK theme in use), and `light`, which sets the light
variant by its one setting (LK-05) and prints the theme in use. `sendkey KEYS` presses keys
over QMP: one to three QEMU key names joined by `-`, such as `meta_l-l` for Super+L.

 Built-in forbids: `error:`,
`failed`, `Traceback`, `segfault`, `apparmor="DENIED"` outside `tests/apparmor-allowed.list`.
Every cell also forbids `[  OK  ]`, the line systemd prints for a unit when the console is not
quiet, so the first boot shows stage 2's own lines alone (03-installer IN-24, 07-security HD-17;
D10.16).

The runner is `tools/matrix.zig`: starts QEMU with an argument vector, a private copy of the
firmware variables, a fresh disk, the image on a virtual CD, the serial console on a pipe, and
QEMU's user
network with `restrict=on`, so the guest reaches the forwarded SSH port and nothing outside
the host (03-installer IN-07: a cell never downloads); answers nothing (the preseed does) but
the passphrase of an encrypted disk at boot (`unlock`) and the keys a screenshot cell presses
(MX-16);
connects over SSH with a test key: the image builder generates the key per build; it exists
only in test images; never committed (03-installer IN-06). It runs the doctor; takes
screenshots over QMP when the cell asks; writes `zig-out/test/<cell>.log`. QEMU starts in its
own process group with the parent-death signal set to SIGKILL (`setpriv --pdeathsig KILL`,
which calls `prctl(PR_SET_PDEATHSIG)`), so it never outlives the runner; on every way out,
SIGINT, SIGTERM and SIGHUP included, the runner kills that group and removes the cell's
directory on the run tmpfs (decision of the project owner, runner speed task).

Speed, within MX-03 (runner speed task, decision of the project owner):

| Part | Setting |
|---|---|
| Cell disk | A qcow2 on virtio-blk in `<cache>/run/<cell>/`, opened `cache=unsafe,aio=io_uring,discard=unmap,detect-zeroes=unmap`. `<cache>/run` is a tmpfs (host memory) the machine's owner mounts once; the runner checks that it is one, creates the cell's directory in it and removes it when the run ends, passed or failed. Without the tmpfs the cell cannot run |
| CPU | `-cpu host` under KVM; TCG with `-cpu max` only when `/dev/kvm` cannot be opened |
| Console | QEMU's standard output, a pipe: each line is matched as it arrives; after the console phase the runner copies the rest to `<cell>.raw`, so the guest never waits. The first SSH phase starts on the `end` line; a refused connection is retried each second |
| Concurrency | Lint, unit tests, both test images and both quick cells start as soon as their inputs exist, at most three cells at once (MX-07); nothing waits on a step it does not depend on. The build captures the output of `pkg`, `image` and `matrix` instead of passing them the terminal, since Zig's build runner starts no other step while one holds it; a step passes on exit status 0 and the tool's success line, and a failure prints the tool's whole output. The per-cell time limit and the connection log (MX-02) stay |

## 4. Hardware checklist

Per release, on three machines of different vendors (one laptop with Wi-Fi), from a USB
stick: boot the image on UEFI with Secure Boot on; install with encryption; first boot
completes; Wi-Fi, sound, Bluetooth, display scaling, suspend and resume, printing to a
network printer; the doctor passes, with `SecureBoot enabled` (R-SEC-07); `zethro-update` from
the previous release. Also per release: the reference box boots to login in under 20 seconds
(R-BASE-04), and the image installs in VirtualBox (R-BASE-05; decision of the project owner,
D08.1). Results in `tests/hardware.md` with the machine models; the project owner runs the
checklist (decision of the project owner, D08.1).
From D10.12 the checklist also holds H-14 to H-25, from the findings of the test host: the
boot order, the first boot's greeter, the console, the greeter's session, Bluetooth, the
idle memory, the doctor's time, the user's `PATH`, the panel, `Go Back`, the kernel's
expected warnings and the custom partitioning entries (decision of the project owner,
D10.12).

## 5. `zethro-doctor`

One check per requirement that a running system can verify; one line each: `ok  R-NET-02
ifconfig present` or `FAIL R-SEC-05 unexpected listener 0.0.0.0:111 rpcbind`. Exit status 1
on any failure, 2 on warnings only. Checks are functions in `tools/doctor/checks/*.zig`,
registered in a table with the requirement ID; the table is the coverage list, and `zig
build check` fails if a requirement marked T in the Chk column of `docs/REQUIREMENTS.md` up
to the current release has no check. The tie is by identifier alone: an entry of any kind
satisfies it, whatever its check proves. At this revision the lint passes over a requirement
row whose cells are not seven and over a release of three parts, so R-SEC-08, three R-PIPE
rows and R-SEC-11 are not required by it (S-01, the security review before 1.0.2).

A requirement a running system cannot verify (an image build, a matrix property) stands in
the table as checked by the matrix or by the build, with the reason. The current release is
the highest release of an increment in the status table of the plan that is not `planned`.
The doctor reads root-only state (the loaded ruleset, sshd's effective configuration) and
runs as root. Resource use (R-BASE-03): memory in use (`MemTotal` less `MemAvailable`, as
`free` reports it) less the doctor's own resident memory, taken at least 60 seconds after
boot (the doctor waits for it), and the disk used by the installed file systems, against the
edition's limits; the memory is judged on a machine whose `MemTotal` is at most the memory
of the edition's smallest cell, 2048 MiB for the server and 8192 MiB for the desktop, as
R-BASE-03 states, and on a larger one reported as skipped with its figure (E, D08.1: the
server at 8 GiB used 377 to 421 MiB, at 2 GiB 275 to 361 MiB); on the desktop, after a
graphical session has been idle, also the CPU of every other process over 10 seconds, at
most 2 percent (04 sec. 4), a process above it named by its pid, its name and its command
line (`/proc/<pid>/cmdline`, its arguments joined by spaces, at most 200 bytes), so a failure
names the script and the script is fixed, not the check; without a session the desktop's
idle figures are reported as not measured. R-SEC-03 (UP-01): `unattended-upgrades` not
installed, `apt-daily.timer` and `apt-daily-upgrade.timer` masked, `zethro-update` present, so
that it is the only updater; R-SEC-04 also fails on any enabled unit of Blueman and, on the
desktop, on a mechanism not `disabled` (07 HD-18). R-RT-01 (from D10.1): cgroups v2
(`/sys/fs/cgroup` of type `cgroup2` in `/proc/mounts`, its
`cgroup.controllers` naming `cpu`, `memory`, `io` and `pids`), Landlock among the active
security modules (`/sys/kernel/security/lsm`), seccomp filters (`/proc/sys/kernel/seccomp/
actions_avail` naming `kill_process`), user namespaces (`/proc/sys/user/max_user_namespaces`
above 0), nftables (the table `inet zethro` loaded, as R-SEC-01), the eBPF tool (`bpftool
version` runs, and the kernel's types in `/sys/kernel/btf/vmlinux`) and AppArmor
(`/sys/module/apparmor/parameters/enabled` is `Y`); one line, and a failure names what is
missing. R-SEC-10 (from D10.1): `ok R-SEC-10 no option chosen` without `/etc/zethro/options`;
otherwise a line per option: `usbguard.service` enabled and active, or, without a USB bus,
enabled with the drop-in of 03 ST-16 current; `auditd.service` enabled
and active, the managed rules file current and every key of 07-security HD-15 in `auditctl
-l`; for `strict`, the managed file of HD-16 current, `ssh.service` and `ssh.socket` masked and
nothing listening on port 22. Under `strict`, R-NET-04 and the SSH part of R-INST-02 report
SSH as turned off by the strict profile instead of checking the running server.
When its parent process is `zethro-update` (`/proc/<ppid>/comm`), which runs it
right after apt (08-pipeline ZU-05), whatever the updater's version, or when `zethro-update`
ran during this boot, `/etc/zethro/release` written after the boot's time (`btime` of
`/proc/stat`) (decision of the project owner, D10.1 decision 2; E, D10.6: a desktop 816 MiB of
800 at the doctor run right after its update), the doctor reports the
idle figures of either edition as not measured, `skip R-BASE-03 idle use not measured: after
an update`. From D10.7 (decision of the project owner) the doctor is
`/usr/bin/zethro-doctor`, with the link `/usr/sbin/zethro-doctor` for the updaters of earlier
releases and the cells' sudoers entry; R-TOOL-05 checks the manual page and `--help` of
`zethro`, `zethro-doctor`, `zethro-setup` and `zethro-update` with Debian's commands. From
D10.6 (decision of the project owner): R-INST-02 checks `/etc/os-release` as 03-installer
IN-16 writes it, `ID=zethro`, `ID_LIKE=debian`, `VERSION_ID` the version of
the installed `zethro-setup`, `VERSION_CODENAME=trixie`, and on UEFI that the first entry of
`BootOrder` (`efibootmgr`), the one the next boot takes, is labelled `Zethro OS`;
From D10.12 (decision of the project owner; E, the test host: the desktop used 1267 MiB with
Xorg on a discrete card): on a machine whose `MemTotal` is above the desktop's smallest cell the
doctor no longer skips the memory but judges it against the hardware figure, 1300 MiB:
`ok R-BASE-03 memory in use <n> MiB, within 1300 MiB (hardware)` or `FAIL ... over 1300 MiB
(hardware)`; the server above its cell is still reported as skipped with its figure, since no
server figure was measured on hardware. The hardware checklist H1 measures the figure again at
each release (`evidence/D10.12.md`).
From D10.12 (decision of the project owner; E, the test host: 21 s, since R-TOOL-04 built the
examples at every run): `zethro-doctor` without an argument takes under 3 seconds on
hardware; R-TOOL-04 builds and runs the examples only with `zethro-doctor --full`, and
otherwise reports `skip R-TOOL-04 not run: give --full`. The matrix's doctor command is
`zethro-doctor --full`, as the cells run it (`tools/remote.zig`); `zethro-update` runs it without.
From D10.11 (decision of the project owner): R-BASE-02 also checks the packages `zethro-*`
the lists name, each installed (03-installer ST-19), and reports each name of
`/var/lib/zethro/pending.list`, the packages stage 2 left for a run with the network (03
ST-05), as `warn R-BASE-02 pending: <package>`, so a system that waits for them says so.
R-BASE-02 checks that `zethro why` answers for every file of every Zethro package and every
file under `/etc` that carries the header of ST-03, and that `dpkg --verify` of the
packages whose files Zethro diverts, `adduser` and `base-files`, names none of
`/etc/adduser.conf`, `/etc/issue` and `/etc/os-release`; the walk of `/etc` reads files of at
most 64 KiB, so the check does not weigh on the memory R-BASE-03 measures after it (E,
D10.6: with `dpkg --verify` of every package before it, a fresh desktop used 832 MiB).
R-NET-01 also fails while a `wpa-` line is left in `/etc/network/interfaces` or
`/etc/netplan/zethro-wifi.yaml` is not mode 0600, and names a migrated Wi-Fi interface,
`Wi-Fi NAME by netplan`, never its SSID or PSK (06-network NP-06, D10.5). A client socket
of systemd-networkd's DHCP client (UDP 68, 546) is a client, not
a listening service (R-SEC-05). In a cell, `ssh doctor` runs stage 2 again and then the
doctor through the test sudoers entry; both must pass.

From H-41 R-INST-05 proves what `/` is on, not what `/etc/crypttab` says: the device behind
`/`, followed through LVM (`lsblk -s`) to the first encrypted device, whose container's header
(under `/dev/disk/by-uuid/`) must be LUKS2 (the magic `LUKS\xba\xbe`, version 2): `ok`; a
plain `/` is a `warn` "root is not encrypted (question 4 answered no)", never a fail. The
plain cells allow that line (`parts/forbids.part`). R-DESK-06 reads back
the boot skins of 03-installer ST-15 on the desktop (the drop-in, the GRUB theme in `/boot`,
the Plymouth alternative) and is `not applicable` on the server; the installer's skin is
verified by the screenshot cells (04 ID-03). R-INST-01 is verified by the matrix (MX-05).

## 6. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version |
| 2 | 2026-10-18 | UEFI-only gap until D01.2 (D01.1) |
| 3 | 2026-10-18 | Quick matrix of D01.2 and its gaps |
| 4 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). |
| 5 | 2026-10-18 | Owner answers to review round 1 (`evidence/docs-review-1.md` sec. 4). Keyword matching, SSH key, MX-01 |
| 6 | 2026-10-18 | Pool of IN-07, by decision of the project owner (D02.1); cells offline |
| 7 | 2026-10-18 | `ssh setup` (D02.1) |
| 8 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). Format defined here |
| 9 | 2026-10-18 | Doctor coverage kinds, current release, root, DHCP client sockets, `ssh doctor` (D02.2) |
| 10 | 2026-10-18 | Desktop quick cell; SSH phases, `screendump`, `greeter`, `session`; resource checks (D03.1) |
| 11 | 2026-10-18 | MX-02, the connection log (D03.1, by decision of the project owner; in the runner from D08.1) |
| 12 | 2026-10-18 | Resource use measured as R-BASE-03 now states (D03.1, by decision of the project owner) |
| 13 | 2026-10-18 | R-BASE-03 on the smallest cell of the edition; `sendkey` and `locked` (D03.1 answers) |
| 14 | 2026-10-18 | `locked` by the binding and `xflock4`; the Super+L key press on the hardware checklist (D03.1, by decision of the project owner) |
| 15 | 2026-10-19 | `locked` by the binding and the key over QMP; revision 14 withdrawn: its premise, a QMP key without effect, came from a wait that matched `loginctl` rows by spacing (E, D03.1) |
| 16 | 2026-10-19 | MX-03 and the runner's speed settings; 8 CPUs in both quick cells (runner speed task, by decision of the project owner) |
| 17 | 2026-10-19 | Runner answers: the session waited for, at most 30 s, looked for each second; no huge pages (decision of the project owner) |
| 18 | 2026-10-19 | QEMU never outlives the runner: parent-death signal, own process group, cleanup on signals (decision of the project owner) |
| 19 | 2026-10-19 | The screen checks `terminal`, `files`, `settings`, `light` (D03.2) |
| 20 | 2026-10-23 | MX-04, the audit in the quick cells (D05.1) |
| 21 | 2026-10-23 | `unlock`; MX-05, the question audit; MX-06, the install time; the encrypted server cells (D06.1 decisions) |
| 22 | 2026-10-23 | Static cells with D06.2, not D06.1 (decision of the project owner on D06.1) |
| 23 | 2026-10-23 | MX-07, 4 CPUs a cell, three cells at once; MX-08, the static cell, its name server 127.0.0.1; the quick BIOS cell `bios-desktop-8g-plain-static-fresh` (D06.2) |
| 24 | 2026-10-24 | MX-09, the repository in every quick cell (D07.1) |
| 25 | 2026-10-29 | MX-10, the update cell (D07.2 decisions) |
| 26 | 2026-10-29 | The memory axis at 4 CPUs; 30 cells; MX-01, MX-02 in the runner; MX-11 to MX-15: names, the previous release, the variants, the reboot, the nightly run (D08.1 decisions) |
| 27 | 2026-10-29 | MX-01: `zig build matrix-list`, since the arguments after `--` reach run steps only |
| 28 | 2026-10-29 | Sec. 5: the memory judged up to the smallest cell's memory; MX-12: no undo in the 8 GiB server cells (D08.1, builder decisions) |
| 29 | 2026-10-29 | Sec. 5: the doctor without its idle figures under `zethro-update`, its parent; MX-12: no undo until the previous release is `v0.8.0` (D08.1, builder decisions) |
| 30 | 2026-10-29 | Sec. 2, MX-11, MX-15, MX-16: the screenshot cells; sec. 3: `sleep`; the boot menu (D08.2, builder decisions) |
| 31 | 2026-10-29 | Sec. 4: the Secure Boot line, the reference box, VirtualBox (D08.1 decisions, in D08.2) |
| 32 | 2026-10-29 | Sec. 2, MX-11, MX-13, MX-15: 34 cells a night, the ninth image; MX-16: the desktop's screenshot cell, the disk after the location; MX-17, the options cell; sec. 5: R-RT-01, R-SEC-10 (D10 decisions, D10.1) |
| 33 | 2026-10-29 | MX-12: the Debian packages the lists added, in the previous repository (D10.1) |
| 34 | 2026-10-30 | MX-17: the options cell with a USB controller; sec. 5: USBGuard without a USB bus (E, D10.1 run 4) |
| 35 | 2026-10-29 | Sec. 3: `@VERSION@` in the expectations (08-pipeline RL-10, D10.2) |
| 36 | 2026-10-29 | Sec. 5: a busy process at idle named by its command line (D10 decisions, D10.2) |
| 37 | 2026-10-30 | MX-07: four cells at once, each claiming its memory; the run tmpfs 32 GiB (decision of the project owner, D10.4) |
| 38 | 2026-10-30 | Sec. 5: R-NET-01 and the Wi-Fi stanza of 06 NP-06 (D10.5) |
| 39 | 2026-10-31 | Sec. 5: os-release, the EFI label, `zethro why` for every Zethro file, `dpkg --verify` (D10.6) |
| 40 | 2026-10-31 | Sec. 5: the doctor in `/usr/bin`; R-TOOL-05 the Zethro commands (D10.7) |
| 41 | 2026-11-02 | Sec. 2: the quick matrix takes the four entries, two screenshot cells and two custom cells; MX-11 the path `custom`; MX-13 four test images in the quick matrix; MX-16 the custom cells; MX-17 the options question preseeded alone (D10.10, decisions of the project owner) |
| 42 | 2026-11-02 | Sec. 5: R-BASE-02 the listed Zethro packages and the pending ones (D10.11, decision of the project owner) |
| 43 | 2026-11-02 | Sec. 5: the doctor under 3 s, R-TOOL-04 behind `--full`, the matrix running it with it (D10.12 item 8, decision of the project owner) |
| 44 | 2026-11-02 | Sec. 5: the desktop's memory judged on hardware against 1300 MiB (D10.12 item 7, decision of the project owner) |
| 45 | 2026-11-02 | MX-18: the boot order checked after a real reboot, every UEFI fresh cell (D10.12 item 2, decision of the project owner) |
| 46 | 2026-11-02 | Sec. 4: the checklist's items H-14 to H-25 (D10.12 item 11, decision of the project owner) |
| 47 | 2026-11-02 | MX-12: the previous release `v1.0.1`, the tree at its test version; MX-19: the upgrade keeps the answers, the local files and the firewall (D10.15, builder decisions) |
| 48 | 2026-11-03 | Sec. 3: every cell forbids `[  OK  ]`; sec. 5: R-SEC-03 the one updater, R-SEC-04 Blueman (D10.16, decisions of the project owner) |
| 49 | 2026-11-03 | MX-11: the path `keep`; MX-20: the keep cells, the directive `follow`, the check `layout`; 38 cells a night (D10.17, decisions of the project owner and builder decisions) |
| 50 | 2026-11-04 | MX-11: the path `language`; MX-21: the language cells; 40 cells a night (D10.18) |
| 51 | 2026-11-04 | Sec. 3: the directive `answer`; MX-11: the path `hand`; MX-20: the keep cells drive the partitioner, the hand cell; MX-16: the partitioner as it is; 41 cells a night (D10.20, H-38, H-40) |
| 52 | 2026-11-08 | MX-11: the path `back`; MX-20: the back cell, the mounts below `/target`, the check `tables`, the hand cell's EFI system partition of 1 GB; 42 cells a night (H-43) |
| 53 | 2026-11-14 | Sec. 5: R-INST-05 proves what `/` is on; a plain root warns (H-41) |
| 54 | 2026-11-14 | Sec. 3: the check `why`, and the doctor's exit 2 passing (why-check, H-41) |
| 55 | 2026-11-14 | Sec. 5: what the coverage rule ties and what the lint passes over (S-01, the security review before 1.0.2) |
