# Zethro OS Execution Plan

Revision 85, 2026-11-15. Location: `docs/execution_plan.md`.

The order in which Zethro OS is built and how each piece is checked and accepted. The
working rules, the secure coding checklist and the test method are those of the Zethro
kernel project, kept as they are; this document restates what the distribution needs.

## 1. Status

| State | Meaning |
|---|---|
| `planned` | Not started |
| `in progress` | A branch exists |
| `delivered` | Branch and delivery note handed over for review |
| `accepted` | Reviewed and merged to `main` |
| `rework` | Returned with findings; the same branch continues |
| `review` | Pushed as `dev/<increment>` and under review by the project owner |
| `accepted-pending` | Reported ready in overnight mode; the next increment is branched from it before the project owner's review and merge (decision of the project owner, 2026-10-29) |

| Increment | Release | Title | Size | State |
|---|---|---|---|---|
| D01.1 | 0.1 | Repository, build and QEMU runner | M | `accepted` |
| D01.2 | 0.1 | Installer image with the preseed | L | `accepted` |
| D02.1 | 0.2 | `zethro-setup` core: steps, idempotence, apt, network, SSH | L | `accepted` |
| D02.2 | 0.2 | Shell, firewall, updates, `zethro-doctor` | M | `accepted` |
| D03.1 | 0.3 | Desktop edition: Xfce and layout | M | `accepted` |
| D03.2 | 0.3 | Theme: design sheet, GTK, icons, fonts, wallpaper, boot and login | L | `accepted` |
| D04.1 | 0.4 | Developer set, upstream extras, examples | M | `accepted` |
| D05.1 | 0.5 | Hardening settings, AppArmor, Lynis | L | `accepted` |
| D06.1 | 0.6 | Installer polish: questions, encryption, UEFI and BIOS, installer skin | L | `accepted` |
| D06.2 | 0.6 | Static network cells | M | `accepted` |
| D07.1 | 0.7 | Packages, signed repository, keyring, reproducible images | L | `accepted` |
| D07.2 | 0.7 | `zethro-update` with undo; the update cell | M | `accepted` |
| D08.1 | 0.8 | Full matrix and nightly report | L | `accepted` |
| D08.2 | 0.8 | Screenshots, GRUB font, hardware checklist | M | `accepted` |
| D09.1 | 0.9 | Website and guides | M | `accepted` |
| D10.1 | 1.0 | Core readiness, security options, installer questions, 1.0 documents | L | `accepted` |
| D10.2 | 1.0 | Release tooling, rehearsed end to end | M | `accepted` |
| D10.4 | 1.0 | Build machine: four cells by memory, its runbook; before D10.3 | S | `accepted` |
| D10.3 | 1.0 | Release 1.0 | M | `in progress` |
| D10.5 | 1.0.1 | Wi-Fi migration; stage 2 hardens before the network and finishes every step | S | `accepted` |
| D10.6 | 1.0.1 | The system names itself: `zethro why`, `os-release`, the boot entry; H1's findings | M | `accepted` |
| D10.7 | 1.0.1 | The commands: `/usr/bin`, root, manual pages; the updater's two failures; the prompt's git | S | `accepted` |
| D10.8 | 1.0.1 | Authorship: the copyright line, the manual pages' authors, the addresses; the custom partitioning entry's name | S | `accepted` |
| D10.9 | 1.0.1 | The documents on the system: `zethro-doc`, a copyright file in every package; the favicon; neutral host names | S | `accepted` |
| D10.10 | 1.0.2 | Installer entries: four entries; the disk question with model, bus and size; the custom partitioning entries; the titles; the disk label | M | `accepted` |
| D10.11 | 1.0.2 | The doctor reports pending packages; a newly listed Zethro package installed | S | `accepted` |
| D10.12 | 1.0.2 | The test host's findings: the boot order, the first boot's greeter and console, the doctor's time and memory, the panel, `Go Back` | L | `accepted` |
| D10.13 | 1.0.2 | `zethro-verify`: a dependency-free verifier of a release, a package of its own, run by `release-verify` | S | `accepted` |
| D10.14 | 1.0.2 | The verifier published beside the images, covered by the release signature | S | `accepted` |
| D10.15 | 1.0.2 | apt upgrade from a real 1.0.1 to the current tree, proven in the matrix | S | `accepted` |
| D10.16 | 1.0.2 | The test host's findings H-26 to H-29 and the menu icon: the icon, Blueman's mechanism, a quiet first boot, one updater | S | `accepted` |
| D10.17 | 1.0.2 | The custom partitioning entries install into free space only; one image, its own entries; the country list | M | `accepted` |
| D10.18 | 1.0.2 | The country screen on English, a regression of D10.17; the language cells | S | `accepted` |
| D10.19 | 1.0.2 | Support intake: issue forms, `SUPPORT.md`, `SECURITY.md`, contributing and conduct documents, the stale-issue workflow; text only | S | `accepted` |
| D10.20 | 1.0.2 | H-38 and H-40: the custom path is the partitioner, not a proposal, with no answer of partman preseeded; the keep cells driven, the hand cell; the lint's private names | S | `accepted` |
| D10.21 | 1.0.2 | KRNL-5820: the core limit in `limits.conf`, an audit result that does not follow directory order; the doctor reads the limit from a login shell | S | `accepted` |
| H-42 | 1.0.2 | The login prompt names Debian as the base (`evidence/H-42.md`) | S | `accepted` |
| H-43 | 1.0.2 | GRUB after the partitioner is entered again: `/dev` bound, the crypttab written whole (`evidence/H-43.md`) | S | `accepted` |
| H-44 | 1.0.2 | The default path entered into the partitioner again: the H-43 hook for every entry (`evidence/H-44.md`) | S | `accepted` |
| H-41 | 1.0.2 | The doctor proves what `/` is on; a plain root warns; the Secure Boot line in the install guide (`evidence/H-41.md`) | S | `accepted` |
| why-check | 1.0.2 | The runner asks `zethro why` for every Zethro-written file on a server and a desktop cell (`evidence/why-check.md`) | S | `accepted` |
| H-50 | 1.0.2 | The lid by two paths: logind suspends on lid close, light-locker locks on every suspend (`evidence/H-50.md`) | S | `accepted` |
| H-51 | after 1.0.2 | The lid switch on one laptop model that sends no input event on lid close | - | `planned` |
| faillock-notes | after 1.0.2 | A release notes line on faillock: failed logins lock the account, and how it is unlocked | - | `planned` |
| console-line | 1.0.2 | A doctor line lost on the console in the options cell: cause not proved; proposed fix, not made: the test doctor unit writes to `/dev/ttyS0` itself (`evidence/console-line.md`) | - | `planned` |
| rfkill | 1.0.3 | rfkill in the network set, so a radio can be blocked and unblocked from the command line | - | `planned` |
| rtkit | 1.0.3 | rtkit in the desktop set, so the audio server may take real-time priority | - | `planned` |
| S-01 | 1.0.2 | The security review before the tag: its findings 1 to 10, each with its test; the chapters as the code has them (`evidence/S-01.md`) | S | `accepted` |
| S-03c | after 1.0.2 | A cell whose network names a boot file, so 03 IN-26 is shown in the emulator | - | `planned` |
| S-09b | after 1.0.2 | Question 5: the installation medium recognised behind a loop or a mapped device (03 IN-17) | - | `planned` |
| S-11 | after 1.0.2 | Password login over SSH and faillock: an account locked from the network while no key exists; fail2ban on the desktop or faillock out of sshd, the owner's choice | - | `planned` |
| S-12 | after 1.0.2 | `zethro-setup`: one failed part of `security`, `options` or `hardening` no longer skips the parts after it | - | `planned` |
| S-13 | after 1.0.2 | `zethro-verify --fingerprint`: a line when the key is not the pinned one | - | `planned` |
| S-14 | after 1.0.2 | A product image checked before it is written: no test material, the pinned keyring; one product cell (08 PB-03) | - | `planned` |
| S-15 | after 1.0.2 | The signing request: the signer writes into a directory of their own (08 RL-11) | - | `planned` |
| S-16 | after 1.0.2 | Doctor R-SEC-01: local and strict rule files named, the base chains compared with the managed file alone | - | `planned` |
| S-17 | after 1.0.2 | Doctor R-SEC-08: apt's insecure options, linked source files, field names without case, the key's path and package | - | `planned` |
| S-18 | after 1.0.2 | Doctor R-NET-04: the settings of 06 SS-04 and SS-05, the whole key exchange list, `Match` blocks, keyboard-interactive login | - | `planned` |
| S-19 | after 1.0.2 | Doctor R-SEC-04: later files beside the sudo, pwquality and coredump files; PAM lines by line and argument; the core pattern | - | `planned` |
| S-20 | after 1.0.2 | Doctor R-SEC-02: a profile disabled or not loaded fails | - | `planned` |
| S-21 | after 1.0.2 | Doctor R-INST-05: a failed command fails; every device below `/`; swap | - | `planned` |
| S-22 | after 1.0.2 | 06 SS-07 kept by the step `ssh` and checked by the doctor; the listener's owner read | - | `planned` |
| S-23 | after 1.0.2 | Doctor: Secure Boot fails with validation disabled in shim; kernel lockdown reported | - | `planned` |
| S-24 | after 1.0.2 | `zethro-doctor --list-managed-ruleset` refuses a namespace that holds a ruleset | - | `planned` |
| S-25 | after 1.0.2 | `zethro why`: the rule of a header by allow-list and escaped; `written by` for managed paths alone | - | `planned` |
| S-26 | after 1.0.2 | The coverage lint: a requirement row of another cell count is an error; releases of three parts | - | `planned` |
| S-27 | after 1.0.2 | `Valid-Until` in the repository's `Release`; the owner's decision, since it obliges a signature at a set interval | - | `planned` |
| S-28 | after 1.0.2 | Upstream archives: redirects held to HTTPS; the archive's mode bits not kept | - | `planned` |
| S-29 | after 1.0.2 | SS-02's key test: a regular file, not followed, and only lines of a key type of 03 IN-09 | - | `planned` |
| S-30 | after 1.0.2 | The `/etc/fstab` block removed by its lines; the live mount options part of the step's check | - | `planned` |
| S-31 | after 1.0.2 | The installer: the passphrase cleared from the database when question 4 is answered no after it | - | `planned` |
| S-32 | after 1.0.2 | `zethro-verify`: `--inrelease` with files a usage error; expiry and revocation named in the manual page | - | `planned` |
| S-33 | after 1.0.2 | `release-adopt` checks the staged images against the signed sums | - | `planned` |
| S-34 | after 1.0.2 | The repository's address: `http://` for the loopback host alone (08 RP-04) | - | `planned` |
| S-35 | after 1.0.2 | The firewall: neighbour discovery not under the shared ICMPv6 limit | - | `planned` |
| S-36 | after 1.0.2 | A policy file the tool wrote and a killed run left is the tool's own; the test passphrase file mode 0600 | - | `planned` |
| D20.x | 2.0 | Live installer; Core preinstalled; kernel editions | - | `planned` |

Size: S small, M medium, L large, from the scope (`docs/PROCESS.md` rule 14). The next increment
is the first row not `accepted`.

## 2. Working rules

Taken unchanged from the Zethro kernel plan, section 2: one increment at a time; branch
`dev/<increment>`; specification before code; tests and expectation files committed before
the code they test; the definition of done; the six-part delivery note; review by the
project owner; `main` moves only by merging an accepted increment.

Definition of done for this repository:

| ID | Check | How |
|---|---|---|
| DD-01 | Builds from a clean tree with Zig 0.17.0 and the Debian tools of 08-pipeline | `zig build` |
| DD-02 | Lint and validation clean: scripts, configuration files, preseed | `zig build check` |
| DD-03 | Quick matrix passes | `zig build check` |
| DD-04 | Unit tests pass | `zig build test` |
| DD-05 | Every security rule on the increment's **Security** line answered with evidence | Section 3 |
| DD-06 | Documents current: requirement states, this plan, the chapters, the guides | Diff |
| DD-07 | Tests were committed before the code | Branch history |
| DD-08 | Delivery note complete | Kernel plan 2.2 |

## 3. Security rules

The checklist SC-01 to SC-13 of the Zethro kernel plan applies to every own file; its
application to this repository is 07-security sec. 5. In brief: validate by allow-list on a
private copy; argument vectors, never shell strings; checksums before unpacking; atomic
writes validated by the consumer; no secrets in logs; static website with one HTML encoder
and a Content-Security-Policy; signed packages and images; test hooks only in test builds.

## 4. Increments

Every increment has: **Read** (chapters), **Files** (created or changed), **Tasks**,
**Evidence**, **Closes** (requirements whose evidence is complete), **Security** (rules to
answer).

### D01.1 Repository, build and QEMU runner

| Field | Content |
|---|---|
| Read | 01, 08, 09; STANDARD |
| Files | `build.zig`, `build.zig.zon`, `conf/base.zon`, `conf/packages/server.list`, `conf/packages/desktop.list`, `tools/matrix.zig`, `tools/lint.zig`, `tests/matrix/README.md`, `docs/BUILD.md` |
| Closes | R-BASE-01, R-BASE-02, R-SEC-09, R-DOC-01, R-DOC-04 |
| Security | SC-02, SC-05, SC-11 |

| # | Task |
|---|---|
| 1 | `build.zig` with the steps of 08 sec. 1 as stubs that fail clearly until implemented; Zig version check. |
| 2 | Package lists with one citation per line; a parser with unit tests; `lint` rejects a line without a citation. |
| 3 | `matrix.zig`: QEMU started by argument vector, firmware copies, serial capture, expectation file matcher (format of the kernel project), SSH into the guest with a test key, doctor run, exit status. |
| 4 | `lint.zig`: ASCII, SPDX header, shell scripts through `shellcheck` when present, configuration files through their validators. |

| Evidence |
|---|
| U: list parser, expectation matcher, argument validation of the runner |
| T: the runner boots Debian's stock netinst image in QEMU and matches its first console line |

### D01.2 Installer image with the preseed

| Field | Content |
|---|---|
| Read | 02, 03 sec. 1 and 2, 08 sec. 2 |
| Files | `conf/preseed/zethro.cfg`, `conf/preseed/partman.recipe`, `conf/preseed/late.sh`, `tools/image.zig`, `tests/matrix/uefi-server-fresh.expect`, `tests/matrix/bios-server-fresh.expect` |
| Closes | R-PIPE-01, R-PIPE-03 |
| Security | SC-01, SC-02, SC-03, SC-11 |

| # | Task |
|---|---|
| 1 | Image builder: fetch and verify the netinst image and the local pool from the pinned snapshot; add preseed, pool, boot menu; rebuild with xorriso. |
| 2 | Preseed: the six questions, the partition recipe, the server list, SSH, the first-boot unit; `late.sh` writes the edition and stage files and installs the sources file of the installed system (03-installer IN-05), nothing else. |
| 3 | Quick matrix: UEFI and BIOS unattended install, boot to login, SSH works. |

| Evidence |
|---|
| T: both quick cells install and boot; the console shows no `error:` |
| U: partition recipe against 16 GiB, 256 GiB and 8 TiB disks; preseed validated by `debconf-set-selections --checkonly` |

### D02.1 `zethro-setup` core

| Field | Content |
|---|---|
| Read | 03 sec. 3; 06 sec. 1 to 3 and 5; 02 sec. 2 |
| Files | `tools/setup/main.zig`, `tools/setup/steps/{check,apt,grub,network,ssh}.zig`, `build.zig` (`pkg`), `conf/netplan/zethro.yaml`, `conf/ssh/10-zethro.conf`, `conf/resolved.conf`, `pkg/zethro-setup/`, `conf/packages/pool.lock`, `tools/image*.zig`, `tools/qemu.zig`, `conf/preseed/late.sh`, `tests/matrix/*.expect` (updated) |
| Closes | R-INST-02, R-INST-03, R-INST-04, R-NET-01, R-NET-03, R-NET-04, R-NET-05 |
| Security | SC-01, SC-02, SC-05, SC-08, SC-13 |

| # | Task |
|---|---|
| 1 | Step framework: `check()` and `apply()`, logging, atomic validated writes (ST-02), managed-file headers and local overrides (ST-03). |
| 2 | Steps `check`, `apt` (repository, list install, purge), `network` (netplan by edition, resolved, timesyncd), `ssh`. |
| 3 | First-boot service; `zethro-setup` as a Debian package. |
| 4 | Rule IDs for the package tables of 02-base (PK-10 onward), so every line of `conf/packages/*.list` cites a rule, not a requirement (D01.1 delivery note). |
| 5 | ST-07: `/etc/grub.d/25_bli` to 0644 by `dpkg-statoverride` on UEFI, GRUB configuration regenerated; the UEFI cells then forbid the GRUB `bli` error again (D01.2). |
| 6 | The pool of 03-installer IN-07: `conf/packages/pool.lock`, fetched once into the cache, pooled on the test image, copied by `late.sh`; cells offline (decision of the project owner, D02.1). |

| Evidence |
|---|
| T: first boot completes unattended; a second run reports no change; a stock Debian 13 VM becomes Zethro server through `zethro-setup` |
| U: each step's `check` against recorded states; a bad netplan file is rejected and the old one stays |

### D02.2 Shell, firewall, updates, `zethro-doctor`

| Field | Content |
|---|---|
| Read | 05 sec. 1; 07 sec. 2 and 3; 09 sec. 5; 06 sec. 4 |
| Files | `tools/setup/steps/{shell,security}.zig` (firewall and updates part), `conf/shell/`, `conf/nftables.conf`, `conf/systemd/nftables-zethro.conf`, `conf/unattended-upgrades/`, `tools/doctor/main.zig`, `tools/doctor/checks/*.zig`, `pkg/zethro-doctor/`, `conf/upstream.zon`, `tools/upstream.zig`, `tools/image*.zig`, `tools/pkg.zig`, `conf/preseed/late.sh`, `tests/matrix/*.expect` |
| Closes | R-BASE-06, R-TOOL-01, R-NET-02, R-SEC-01, R-SEC-03, R-SEC-05 |
| Security | SC-04, SC-05, SC-08, SC-10 |

| # | Task |
|---|---|
| 1 | zsh configuration, the Starship release binary from upstream by checksum, aliases, history; shell start time measured. |
| 2 | nftables ruleset with the local include; unattended-upgrades; reboot notice. |
| 3 | Doctor with the check table keyed by requirement; the coverage check in `zig build check`. |

| Evidence |
|---|
| T: doctor passes on both quick cells; listening sockets are only SSH; dropped packets are logged and rate-limited |
| U: doctor checks against recorded states, including failures |

### D03.1 Desktop edition

| Field | Content |
|---|---|
| Read | 04 sec. 1, 3, 4; 02 sec. 2 desktop list |
| Files | `conf/packages/desktop.list` (filled), `tools/setup/steps/desktop.zig`, `conf/xfce/` (panel, keyboard, defaults), `conf/lightdm/`, `tests/matrix/*desktop*.expect`, `tools/doctor/checks/resources.zig`, `tools/expect.zig`, `tools/runner.zig`, `tools/qemu.zig`, `tools/qmp.zig`, `tools/image*.zig`, `build.zig` |
| Closes | R-DESK-01, R-DESK-03, R-DESK-04, R-BASE-03 |
| Security | SC-10 |

| # | Task |
|---|---|
| 1 | Desktop list; Xfce defaults as `/etc/xdg` files; panel, keys, workspaces; LightDM. |
| 2 | Idle memory and CPU measured in the matrix; screenshot capture over QMP. |

| Evidence |
|---|
| T: desktop cells reach the login screen and a session; idle memory under 700 MiB |
| H: Wi-Fi, sound, scaling and printing on one laptop from the settings application |

### D03.2 Theme

| Field | Content |
|---|---|
| Read | 04 sec. 2 |
| Files | `theme/design.zon`, `theme/gtk/`, `theme/icons/`, `theme/terminal.zon`, `theme/wallpaper/`, `theme/plymouth/`, `theme/grub/`, `theme/lightdm/`, `tools/theme.zig`, `pkg/zethro-theme/` |
| Closes | R-DESK-02, R-DESK-05 |
| Security | SC-04 |

| # | Task |
|---|---|
| 1 | Design sheet, the mark and wordmark, and the generator that writes GTK overrides, terminal schemes and the LightDM theme from it; the GRUB, installer and Plymouth skins follow in D06.1 from the same generator. |
| 2 | Wallpaper, dark and light, three sizes, with SVG source and license. |
| 3 | Dark and light switch without logout. |

| Evidence |
|---|
| T: screenshots of login, desktop, terminal, files, settings in both variants, reviewed by a person |
| U: generator output stable for a fixed design sheet |

### D04.1 Developer set, upstream extras, examples

| Field | Content |
|---|---|
| Read | 05 sec. 2 and 3; 02 sec. 3 |
| Files | `conf/upstream.zon`, `tools/setup/steps/{upstream,examples}.zig`, `conf/editors/`, `conf/mc/`, `examples/`, `pkg/zethro-examples/` |
| Closes | R-TOOL-02, R-TOOL-03, R-TOOL-04, R-TOOL-05 |
| Security | SC-01, SC-03, SC-07, SC-11 |

| # | Task |
|---|---|
| 1 | Upstream step: download, SHA-256, unpack under `/opt`, links; Zig, Lite XL, Starship. |
| 2 | Editor configurations and colour schemes; Midnight Commander skin; git template. |
| 3 | Examples and their doctor check. |

| Evidence |
|---|
| T: the three examples build and run on both editions; `zig version` equals the pin |
| N: a wrong checksum stops the step and installs nothing |

### D05.1 Hardening settings, AppArmor, Lynis

| Field | Content |
|---|---|
| Read | 07 sec. 1, 4, 5 |
| Files | `tools/setup/steps/security.zig` (hardening part), `conf/sysctl.d/`, `conf/modprobe.d/`, `conf/sudoers.d/`, `conf/pam/`, `conf/systemd/`, `tests/lynis-accepted.list`, `docs/guides/admin.md` (relax instructions); by the owner's answers also `tools/setup/steps/hardening.zig`, `mounts.zig`, `apt.zig` (debconf answers), `ssh.zig` (fail2ban jail), `conf/debconf/`, `conf/fail2ban/`, `conf/ssh/`, `tools/doctor/checks/hardening.zig`, `network.zig` |
| Closes | R-SEC-02, R-SEC-04, R-SEC-06 |
| Security | SC-06, SC-08, SC-10, SC-12, SC-13 |

| # | Task |
|---|---|
| 1 | Every setting of 07 sec. 4 as its own file with a read-back check in the doctor. |
| 2 | AppArmor enforce verification; service masks by edition. |
| 3 | Lynis in the matrix; accepted list with reasons; index at least 80. |
| 4 | The desktop panel's reboot notice of 07 sec. 3 (moved from D03.1): proposal, a generic-monitor plugin in the top bar (`xfce4-genmon-plugin`, to be named in 02-base PK-17) running a fixed command that prints a line only when a newer kernel than the running one is in `/boot`, the test of the shell's login notice, so the bar is empty until a reboot is due. |

| Evidence |
|---|
| A: Lynis index at least 80 on both editions |
| T: each setting read back; each relax instruction tested once |

### D06.1 Installer polish

| Field | Content |
|---|---|
| Read | 03 sec. 2 |
| Files | `conf/preseed/zethro.cfg`, `conf/preseed/partman.recipe`, `tools/image.zig` (boot menu and theme), `theme/installer/`, `theme/grub/`, `theme/plymouth/`, `tests/matrix/*encrypted*.expect`, `tests/matrix/*screens*.expect`; by the owner's decisions also `conf/preseed/zethro.templates`, `encrypt.sh`, `sshkey.sh`, `test.cfg`, `tools/installer.zig` (`zethro-di`), `tools/imagefiles.zig`, `image_build.zig`, `cpio.zig`, `theme.zig`, `theme_gen.zig`, `expect.zig`, `runner.zig`, `matrix.zig`, `tools/setup/steps/desktop.zig`, `tools/setup/interfaces.zig`, `tools/doctor/checks/`, `docs/guides/install.md` |
| Closes | R-INST-01, R-INST-05; R-DESK-06 moves to D08.1 with its screenshot cells |
| Security | SC-01, SC-02 |

| # | Task |
|---|---|
| 1 | Only the six questions, in the installer's order, the encryption question Zethro's own (03-installer IN-08); the SSH key pasted and validated (IN-09); encryption path verified, without the erase; the question audit (IN-10); the partition recipe test of `tools/partman.zig` extended to 16, 32, 120, 1024 and 8192 GiB (03-installer IN-01 then names these sizes). |
| 2 | Installer identity: the image's boot menus, GRUB on UEFI and isolinux on BIOS; the installer banner with the mark and wordmark and the GTK theme files in a second initrd (IN-12); the installed system's GRUB theme, timeout and `splash` in one drop-in, and the Plymouth theme (ST-15), all generated from `design.zon` (04 sec. 2.1). The screenshot cells move to D08.1 task 3 (decision of the project owner, D06.1). |
| 3 | Installation time measured in the cells (09-testing MX-06); the reference box measured by the project owner, one row in the evidence. |
| 4 | The NP-01 migration of bonds, bridges, VLANs and static IPv6 into the netplan file (06-network NP-01; decision of the project owner, D02.1). |

| Evidence |
|---|
| T: encrypted and plain cells, UEFI and BIOS; each cell audits the questions of the installer (03-installer IN-10, 09-testing MX-05) and fails on one that no preseed answers |
| H: installation under 15 minutes on the reference box |

### D06.2 Static network cells

| Field | Content |
|---|---|
| Read | 06 sec. 2; 09 sec. 2 and 3 |
| Files | `tests/matrix/bios-desktop-static-fresh.expect` (from `bios-desktop-fresh.expect`), `tests/matrix/README.md`, `conf/preseed/zethro.cfg`, `conf/preseed/test.cfg` (comment), `tools/imagefiles.zig` and `image_build.zig` (the static answers of the desktop test image), `tools/qemu.zig` and `matrix.zig` (`--guest`), `tools/doctor/checks/network.zig`, `build.zig`, `build_data.zig` |
| Closes | - |
| Security | SC-02 |

| # | Task |
|---|---|
| 1 | The static cells of 09-testing sec. 2: the BIOS desktop of the quick matrix installs with a static address through netplan instead of DHCP, the test image answering the installer's network questions; the doctor's R-NET-01 and R-NET-03 read the static entry back (decision of the project owner, D06.1). |
| 2 | 06 NP-01: the product preseed sets `netcfg/target_network_config` to `ifupdown`, so the desktop's address reaches the interfaces file and the migration (decision of the project owner, D06.2). |
| 3 | 09 MX-07: 4 CPUs a cell, at most three cells at once, the quick matrix measured before and after (decision of the project owner, D06.2). |
| 4 | 05 SH-04: the shell start measured in the 4-CPU cells, both quick cells, limit 100 ms (decision of the project owner on D06.2). |

| Evidence |
|---|
| T: the static quick cell passes; the netplan file names the address the test preseed set |
| T: the quick matrix's wall time and stage times at 8 and at 4 CPUs a cell |

### D07.1 Packages, signed repository, keyring, reproducible images

| Field | Content |
|---|---|
| Read | 08 sec. 1 to 3; 02 sec. 1; 03 sec. 1 and 2; 09 sec. 2 and 3 |
| Files | `build.zig.zon` (0.7.0), `conf/repo.zon`, `tools/repo.zig` and `repo_cmd.zig`, `tools/keyring.zig`, `tools/pkg.zig` (`zethro-keyring`), `conf/preseed/late.sh`, `tools/imagefiles.zig`, `tools/image_build.zig`, the runner's file server `tools/serve.zig` and `tools/qemu.zig`, `tools/doctor/checks/archive.zig`, `tests/matrix/*.expect`, `conf/base.zon`, `tools/base.zig`, `conf/packages/pool.lock`, `tools/image_pool.zig` and the image's repository indexes (task 7), `docs/STYLE.md` (B19), `build.zig` and `build_pkg.zig` |
| Closes | R-PIPE-02, R-PIPE-04 |
| Security | SC-03, SC-07, SC-10, SC-11 |

| # | Task |
|---|---|
| 1 | The version 0.7.0 (decision of the project owner, D07.1). |
| 2 | `conf/repo.zon`: the repository's address, `https://repo.zethro.pro/` from 2026-10-30, a placeholder until then, read by everything that needs it; test images override it (decision of the project owner, D07.1). |
| 3 | `zig build repo -Dsigning-key=<dir>`: the `zethro` suite with its pool, `Packages`, `Release` and the signed `InRelease`; it refuses without the key. The matrix signs with a test key generated per build under the cache; the project owner creates the release key before D10.1 (decision of the project owner, D07.1). |
| 4 | The `zethro-keyring` package: the public key and the `zethro` source; on every image and installed in stage 1 (RP-02). |
| 5 | apt verification: on the build machine, apt accepts the repository with its key and refuses it with another; in both quick cells the installed system fetches the test repository from a static file server the runner starts, reachable from the guest only (QEMU `guestfwd`), and verifies it (decision of the project owner, D07.1). |
| 6 | Two builds of a product image from one commit are identical byte for byte; timestamps from the commit date (PB-01). |
| 7 | The netinst of the pinned point release becomes the base image in place of the local DVD-1, fetched from `cdimage.debian.org`, following its redirect to a Debian mirror, against Debian's CD signing key and recorded in the fetch log; every image carries its own pool in its package repository and stage 1 installs from it (03-installer IN-07) (decisions of the project owner, D07.1). |

| Evidence |
|---|
| T: `zig build repo` builds and signs; apt on the build machine accepts the repository with its key and refuses it with another |
| T: both quick cells fetch and verify the test repository |
| T: two product images from one commit are identical |

### D07.2 `zethro-update` with undo; the update cell

| Field | Content |
|---|---|
| Read | 08 sec. 3 and 4; 09 sec. 2 and 3 |
| Files | `tools/update.zig` and `tools/update/`, `tools/pkg.zig` (`zethro-update`), `tools/repo_cmd.zig`, `build.zig`, `build_pkg.zig`, `build_data.zig`, `tools/image.zig` and `image_build.zig`, `tools/testimage.zig`, `tools/remote.zig`, `tools/expect.zig`, `tests/matrix/uefi-server-encrypted-update.expect` |
| Closes | R-PIPE-05, R-SEC-08 |
| Security | SC-03, SC-07, SC-10, SC-11 |

| # | Task |
|---|---|
| 1 | `zethro-update` with the undo of the Zethro part (08 sec. 4, ZU-01 to ZU-07); it verifies before install. |
| 2 | The update cell (09 MX-10): the branch's own server test image updates to the test version of the same tree, served by the runner, passes the doctor, and the undo restores the image's Zethro packages (decision of the project owner, D07.2). The cell from the previous release starts at D08.1, from the first tag that carries `zethro-update`. |

| Evidence |
|---|
| T: the update cell: the branch's image updates to `<version>+t1` and passes the doctor; the undo restores its Zethro packages at `<version>` and the doctor passes again |

### D08.1 Full matrix and nightly report

| Field | Content |
|---|---|
| Read | 09 sec. 2 and 3; 03 IN-06 |
| Files | `build.zig.zon` (0.8.0), `tools/cells.zig`, `conf/matrix.zon`, `tests/matrix/` (every cell, its parts), `tools/expect.zig` (`include`, `reboot`, the scope of `allow`), `tools/runner.zig` (connection log, reboot, result file), `tools/matrix.zig` (report), `tools/lint*.zig` (MX-01), `tools/image*.zig` (variants, the previous release), `build.zig`, `build_pkg.zig`, `build_data.zig`, `conf/host/zethro-matrix.service`, `conf/host/zethro-matrix.timer`, `docs/guides/admin.md` |
| Closes | rules MX-01 and MX-02 of 09-testing |
| Security | SC-05 |

| # | Task |
|---|---|
| 1 | The version 0.8.0; the previous release `v0.7.0` (decision of the project owner, D08.1). |
| 2 | The UEFI cells reboot after stage 2 (09 MX-14): the GRUB `bli` line of 03-installer ST-07 allowed on the first boot and forbidden on the second; stage 1 stays Debian's (decision of the project owner, D02.1). |
| 3 | The connection log in every cell (09 MX-02; decision of the project owner, D03.1). |
| 4 | The full matrix of 09 sec. 2: the memory axis at 4 CPUs, 30 cells, eight test images per run, the previous release's cells (MX-11 to MX-13), the count checked by the lint (MX-01); `zig build matrix` and its report; the timer and service units under `conf/host/`, documented in the admin guide (MX-15; decisions of the project owner, D08.1). |

| Evidence |
|---|
| T: one complete nightly report without failure |

### D08.2 Screenshots, GRUB font, hardware checklist

| Field | Content |
|---|---|
| Read | 09 sec. 4; 04 sec. 2.1 |
| Files | `tests/matrix/` (screenshot cells), `tools/runner.zig` (timed screendumps), `tools/theme_boot.zig` (the GRUB font), `tests/hardware.md` |
| Closes | R-BASE-04, R-BASE-05, R-SEC-07, R-DESK-06 |
| Security | SC-05 |

| # | Task |
|---|---|
| 1 | The screenshot cells of 04-desktop ID-03, moved from D06.1: the graphical installer writes nothing to the serial line, so the runner takes QEMU screendumps at timed points after the serial line goes quiet, at the language, disk and progress screens (decision of the project owner, D06.1). |
| 2 | GRUB's font built from DejaVu Sans, as 04-desktop sec. 2.1 first named it, in place of Unifont (BT-02; decision of the project owner, D06.1). |
| 3 | `tests/hardware.md`, the checklist of 09 sec. 4 with VirtualBox among its items; the H items, the reference box among them, are the project owner's (decision of the project owner, D08.1). |

| Evidence |
|---|
| T: the screenshot cells pass and their screens are in the evidence |
| H: the checklist on the three machines of the Test machines row in `docs/PROCESS.md`, Secure Boot on |

### D09.1 Website and guides

| Field | Content |
|---|---|
| Read | 08 sec. 5; 04 sec. 2 |
| Files | `site/`, `tools/site.zig`, `docs/guides/{install,user,admin}.md` |
| Closes | R-PIPE-07, R-DOC-03 |
| Security | SC-04, SC-10 |

| Evidence |
|---|
| I: the site builds from the repository alone; every page carries the policy header; the HTML validates |

### D10.1 Core readiness, security options, installer questions, 1.0 documents

| Field | Content |
|---|---|
| Read | REQUIREMENTS sec. 3, 4.6, 4.9; 02 sec. 2; 03 sec. 1 to 3; 07 sec. 2 and 4; 09 sec. 2, 3 and 5 |
| Files | `docs/REQUIREMENTS.md`, the chapters, `docs/guides/`, `README.md`, `SECURITY.md`; `conf/packages/` (`server.list`, `options.list`, `pool.lock`); `conf/preseed/` (`encrypt.sh`, `options.sh`, `zethro.templates`, `test.cfg`); `conf/nftables*.conf`, `conf/audit/`; `tools/setup/steps/options.zig`, `tools/doctor/checks/core.zig`, `tools/doctor/checks/options.zig`; `tools/imagefiles.zig`, `tools/image*.zig`, `tools/cells.zig`, `tests/matrix/` |
| Closes | R-RT-01, R-SEC-10 |
| Security | SC-01, SC-02, SC-05, SC-10 |

| # | Task |
|---|---|
| 1 | R-RT-01 without sched_ext, which moves to R-RT-02 with a revision line, since Debian 13's kernel lacks it (decision of the project owner, D10); the eBPF tool `bpftool` on both editions; the doctor's check of R-RT-01. |
| 2 | R-SEC-10: one question, shown only in the install of Debian's advanced entry, offers USBGuard, auditd with a baseline rule set and, on the server, the strict profile; the default install keeps its six questions (decision of the project owner, D10); stage 2 applies the choice; the doctor checks it; a cell installs with every option. |
| 3 | GRUB stays on Unifont (decision of the project owner, D10, confirming D08.2). |
| 4 | Two or more disks: the product preseed presets the guided method on the chosen disk, so no seventh question appears; a two-disk screenshot cell (decision of the project owner, D10). |
| 5 | The question audit runs at the priority the product install uses, so it sees what the user sees (decision of the project owner, D10). |
| 6 | Every 1.0 document current: requirement states, the chapters, the guides, `README.md`, `SECURITY.md` (decision of the project owner, D10). |

| Evidence |
|---|
| T: the quick matrix and one nightly run pass, the options cell and the two-disk screenshot cell among them |
| I: every requirement's state current; the documents of task 6 read through |

### D10.2 Release tooling, rehearsed end to end

| Field | Content |
|---|---|
| Read | 08 sec. 1, 2 and 3; REQUIREMENTS sec. 3 |
| Files | `docs/RELEASING.md`, `docs/spec/08-pipeline.md` (sec. 6), `docs/spec/09-testing.md` (sec. 3), `build.zig`, `build_release.zig`, `build_matrix.zig`, `tools/release.zig`, `tools/point*.zig`, `tools/stage.zig`, `tools/publish.zig`, `tools/verify.zig`, `tools/site*.zig`, `tools/keyring.zig`, `tools/expect*.zig`, `tools/runner.zig`, `tools/matrix.zig`, `conf/base.zon`, `conf/packages/pool.lock`, `conf/host/zethro-matrix.service`, `tests/matrix/parts/`, `docs/BUILD.md`, `docs/guides/admin.md` |
| Closes | R-PIPE-06 by its rehearsal |
| Security | SC-03, SC-07, SC-10 |

| # | Task |
|---|---|
| 1 | `zig build release`: images, packages, repository, the matrix, checksums, signatures and the site, signed with `-Dsigning-key`, refusing on any failure and on a tree whose `HEAD` is not the release tag (08 sec. 1, PB-04). |
| 2 | The point-release process of R-PIPE-06 in `docs/RELEASING.md`: a Debian point release detected, the base and the pool pinned again, built, tested and staged by the pipeline without manual steps (decision of the project owner, D10). |
| 3 | The rehearsal end to end with a test key, a test address and a test tag: the release staged, published to the test address and verified from it as a user would: signatures, checksums, the repository by apt, the site's links (decision of the project owner, D10). |

| Evidence |
|---|
| I: the rehearsal from a fresh clone at the test tag, its times within one week |

### D10.4 Build machine: four cells by memory, its runbook

Before D10.3, though numbered after it (decision of the project owner, 2026-10-30).

| Field | Content |
|---|---|
| Read | 09 sec. 3; `tests/matrix/README.md`; `docs/guides/admin.md` |
| Files | `docs/spec/09-testing.md` (MX-07), `build_matrix.zig`, `tools/cells.zig`, `tests/matrix/README.md`, `docs/BUILD.md`, `docs/guides/admin.md` |
| Closes | Nothing new; R-PIPE-03's three hours with more room |
| Security | SC-10 |

| # | Task |
|---|---|
| 1 | MX-07: four cells at once, the run tmpfs 32 GiB, each cell's step claiming its memory so the build runner schedules the cells by memory; the full and the quick matrix measured before and after (decision of the project owner, 2026-10-30). |
| 2 | The build machine's runbook in `docs/guides/admin.md`: Incus with the restricted socket, the three development packages, the nightly timer (decision of the project owner, 2026-10-30). |

| Evidence |
|---|
| E: the full matrix's wall time, load and cells' seconds before and after |

### D10.3 Release 1.0

| Field | Content |
|---|---|
| Read | `docs/RELEASING.md`; REQUIREMENTS sec. 3; 08 sec. 2, 3 and 6 |
| Files | `LICENSE`, `NOTICE`, `CONTRIBUTING.md`, `README.md`, `docs/TRADEMARK.md`, `docs/guides/host.md`, `theme/LICENSES`, the SPDX line of every own file; `conf/repo.zon`, `build.zig.zon`, `docs/REQUIREMENTS.md` (states), 08, `docs/RELEASING.md`, `docs/BUILD.md`, `docs/guides/admin.md`; `build.zig`, `build_release.zig`, `build_pkg.zig`, `build_matrix.zig`; `tools/release.zig`, `tools/stage.zig`, `tools/sign*.zig`, `tools/repo_cmd.zig` and their tests; `evidence/D10.3.md` |
| Closes | Release 1.0 of REQUIREMENTS sec. 3 |
| Security | SC-01, SC-05, SC-07, SC-10, SC-11 |

| # | Task |
|---|---|
| 1 | The release key stays in the project owner's keyring: the build takes its public half, `-Drelease-key`, checked against the fingerprint pinned in `conf/repo.zon`; `release` stops at the signing request in `/store/zethro/release/<version>/`; the owner signs with `gpg` in their own session; `release-adopt` checks and takes in the two signatures (08 PB-04, RL-11, RL-12; decisions of the project owner, D10.3). |
| 2 | The repository's address `https://repo.zethro.pro/`; no mirror for 1.0, the address's host the only one (decisions of the project owner). |
| 3 | The version 1.0.0 in `build.zig.zon`, so the project owner's tag `v1.0.0` is the release's. |
| 4 | The rehearsal from a fresh clone with the second local account `zsigner` holding the test key and signing as the owner does (RL-09; decision of the project owner, D10.3). |
| 5 | At the tag `v1.0.0`, which the project owner creates: `zig build release` up to the request; then the owner's signatures, `release-adopt`, `publish` and `release-verify`. |
| 6 | Every requirement of 1.0 verified, the hardware checklist's among them. |
| 7 | The licence: `LICENSE` Apache-2.0, `NOTICE` naming the project owner as copyright holder, the SPDX line of every own file and its lint, `CONTRIBUTING.md` without the Developer Certificate of Origin, rule 15 of `docs/PROCESS.md` standing, `docs/TRADEMARK.md`: the names and marks are the owner's and not licensed, with the uses permitted and refused (decision of the project owner, D10.3). |
| 8 | `docs/guides/host.md`: the build host from a bare Debian 13 to a working builder, from the administrator guide and what the build machine showed (decision of the project owner, D10.3). |

| Evidence |
|---|
| T: the unit tests of the request and of every refusal of `release-adopt`; the quick matrix |
| I: the rehearsal with `zsigner`; the request of `v1.0.0`; every must requirement of 1.0 in state V; the release published and verified from its address |

### D10.5 Wi-Fi migration; hardening first (1.0.1)

The hardware checklist's machine H1, installed over Wi-Fi, ended stage 2 at `network: FAIL
Unmigratable`, before the firewall and the hardening: a 1.0 blocker (decision of the project
owner). Release 1.0.1 replaces the unsigned request of 1.0.0.

| Field | Content |
|---|---|
| Read | 06 sec. 2; 03 sec. 3; 09 sec. 5 |
| Files | 06, 03, 05, 09; `conf/shell/starship.toml`; `tools/setup/interfaces*.zig`, `tools/setup/steps/network.zig`, `tools/setup.zig`, `tools/doctor/checks/network.zig` and their tests; `build.zig.zon` |
| Closes | - |
| Security | SC-01, SC-02, SC-04, SC-11 |

| # | Task |
|---|---|
| 1 | NP-06: a Wi-Fi stanza, `wpa-ssid` and `wpa-psk` with DHCP or a static address, migrated to `/etc/netplan/zethro-wifi.yaml`, mode 0600, for `wpa_supplicant`; a unit test on the installer's exact stanza; the doctor checks the stanza is gone. |
| 2 | ST-17: `security` before `network`; a failed step reported and the run continued; the unit fails at the end with the list. |
| 3 | The version 1.0.1. |
| 4 | The prompt of 05 sec. 1: one line, user@host in accent, the directory, the prompt character U+276F in accent; the time in the right prompt alone; no symbol outside ASCII but that character (decision of the project owner). |

| Evidence |
|---|
| T: the unit tests; the quick and the full matrix |

### D10.6 The system names itself (1.0.1)

| Field | Content |
|---|---|
| Read | 03 sec. 2 and 3; 05 sec. 4; 08 sec. 3; 09 sec. 5 |
| Files | 02, 03, 05, 08, 09; `conf/releases.zon`, `conf/packages/server.list`, `pool.lock`, `conf/preseed/late.sh`, `conf/shell/`; `tools/zethro.zig`, `tools/why*.zig`, `tools/pkg*.zig`, `tools/setup/steps/{check,grub,shell}.zig`, `tools/doctor/checks/` and their tests |
| Closes | - |
| Security | SC-01, SC-05, SC-11; CF-04 |

| # | Task |
|---|---|
| 1 | `zethro why` for a path, a package and a port (05 ZW-01 to ZW-04); the package changelog (08 RP-08); the doctor checks that every Zethro file answers. |
| 2 | `/etc/os-release` as Zethro OS, `VERSION_CODENAME=trixie`; GRUB's menu title follows; `/etc/issue` and the login message name the release; fastfetch with the mark in ASCII (03 IN-16, ST-18; 02 PK-21; 05 ZW-05). |
| 3 | The UEFI entry `Zethro OS`, first in `BootOrder`; the doctor checks the label (03 IN-16). |
| 4 | Machine H1's findings decided and recorded: the time zone, the console keymap, `wireless-tools`, `/etc/adduser.conf` (diverted, ST-18; `dpkg --verify` in the doctor), idle memory, boot time. |

| Evidence |
|---|
| T: unit tests; the quick and the full matrix |
| I: H1's probe output, read in the evidence |

### D10.7 The commands (1.0.1)

| Field | Content |
|---|---|
| Read | 05 sec. 1, 3 and 4; 08 sec. 3 and 4; 09 sec. 5 |
| Files | 05, 08, 09, the plan, `docs/guides/install.md`; `conf/man/`, `conf/shell/starship.toml`; `tools/pkg.zig`, `tools/doctor.zig`, `tools/setup.zig`, `tools/update.zig`, `tools/update/run.zig`, `tools/doctor/checks/tools.zig`, `tools/lint.zig` and their tests |
| Closes | - |
| Security | SC-01, SC-04 |

| # | Task |
|---|---|
| 1 | `zethro-doctor` and `zethro` in `/usr/bin`, the link `/usr/sbin/zethro-doctor` kept (08 sec. 3). |
| 2 | The root-only commands say so without root; `--help` for each (05 DV-03). |
| 3 | A manual page per command, checked by the doctor (05 DV-03, 09 sec. 5). |
| 4 | `zethro-update` tells an unreachable repository from an unverified one (08 ZU-01, ZU-02). |
| 5 | The git branch in the prompt again (05 sec. 1). |

| Evidence |
|---|
| T: unit tests; the full matrix |

### D10.8 Authorship (1.0.1)

| Field | Content |
|---|---|
| Read | REQUIREMENTS R-DOC-01; 03 sec. 1; 05 DV-03 |
| Files | REQUIREMENTS, 03, 05, the plan, `NOTICE`, `SECURITY.md`, `CONTRIBUTING.md`, `docs/TRADEMARK.md`, the install and administrator guides; every own source and configuration file's header; `conf/man/`; `tools/lint.zig`, `tools/why.zig`, `tools/point.zig`, `tools/imagefiles.zig` and their tests |
| Closes | - |
| Security | - |

| # | Task |
|---|---|
| 1 | After the SPDX line, `Copyright 2026 George Vasilache <george@zethro.pro>` in every own source and configuration file; the lint checks both lines (R-DOC-01). |
| 2 | Each manual page ends with AUTHOR and COPYRIGHT in the GNU form (05 DV-03). |
| 3 | `george@zethro.pro` in `NOTICE` and the trademark policy; `security@zethro.pro` in `SECURITY.md`; `support_os@zethro.pro` in the install and administrator guides. |
| 4 | The custom partitioning entry's name and what the install guide says of it (03 sec. 1). |

| Evidence |
|---|
| T: the lint over the tree; unit tests; the full matrix |

### D10.9 The documents on the system (1.0.1)

| Field | Content |
|---|---|
| Read | 02 PK-16; 05 DV-01, ZW-01; 08 RP-08; `theme/mark/README.md`, `theme/LICENSES` |
| Files | 02, 05, 08, the plan, `docs/PROCESS.md`, `docs/REQUIREMENTS.md` D-12, 01 sec. 4, `evidence/D10.4.md`; `conf/packages/server.list`; `tools/pkg.zig`, `tools/pkg_doc.zig`, `tools/why.zig`, `tools/why_run.zig`, `tools/image.zig`, `tools/image_build.zig`, `build_pkg.zig`, `build_matrix.zig` and their tests; `theme/render.py` |
| Closes | - |
| Security | SC-02, SC-11 |

| # | Task |
|---|---|
| 1 | `zethro-doc`, architecture all: the specification in `/usr/share/doc/zethro/spec/`, the guides in `/usr/share/doc/zethro/guides/` (05 DV-06); in the pool, the repository and `server.list`, so both editions install it (02 PK-16). |
| 2 | `zethro why` names the installed chapter of its answer (05 ZW-06). |
| 3 | `/usr/share/doc/<name>/copyright` in the machine-readable format in every Zethro package, the theme's with the terms of `theme/LICENSES` (08 RP-09). |
| 4 | `theme/render.py` writes `favicon.ico` with the three sizes the README names. |
| 5 | The build hosts by role, without names, places or hardware, in `docs/PROCESS.md`, D-12 and 01 sec. 4; the build user's home in `evidence/D10.4.md` likewise; the sizes of `docs/PROCESS.md` rule 14 and of the plan without hours (decisions of the project owner, `evidence/sweep-1.0.md`). |

| Evidence |
|---|
| T: unit tests; the packages' contents; the quick matrix; the full matrix |

### D10.10 Installer entries (1.0.2)

From the hardware test of 1.0.1 (decisions of the project owner, 2026-11-02).

| Field | Content |
|---|---|
| Read | 03 sec. 1, sec. 2, IN-01, IN-06, IN-08, IN-09, IN-10, IN-11, IN-14; 09 MX-11, MX-13, MX-16 |
| Files | 02, 03, 07, 09, the plan, `docs/PROCESS.md` sec. 5, the install and administrator guides; `conf/preseed/` (`encrypt.sh`, `sshkey.sh`, `options.sh`, `custom.sh`, `title.templates`, `zethro.templates`, `test.cfg`, the custom partitioning recipes); `tools/disks.zig`, `tools/installer.zig`, `tools/imagefiles.zig`, `tools/image_build.zig`, `tools/image_test_values.zig`, `tools/partman.zig`, `tools/cells.zig`, `build_matrix.zig`, `tests/matrix/` and their tests |
| Closes | - |
| Security | SC-01, SC-02, ST-06 |

| # | Task |
|---|---|
| 1 | The boot menus: `Install Zethro OS desktop`, `Install Zethro OS server`, and each `(custom partitioning)`, nothing else; accessibility on the first screen's keys (03 sec. 1, IN-19). |
| 2 | Question 5 Zethro's: every storage unit with its model, bus and size, the installation medium left out, one whole unit, its one line under the title; no other partitioning question (03 IN-17). |
| 3 | Nothing written before the last question: questions 4, 5, the passphrase and 6 before partman writes (03 IN-09, IN-21). |
| 4 | The custom partitioning entries: the plain entry's install with question 5 replaced by partman's menu, once, with the EFI system partition and `/boot` proposed and `/` the user's, encrypted or not; an encrypted volume without `/boot` refused before the passphrase; nothing else of Debian's installer (03 IN-18). |
| 5 | No security options question in any entry (03 IN-14). |
| 6 | `Zethro OS` in the installer's main menu title (03 IN-19). |
| 7 | `/.disk/info` reads `Zethro OS <version> <edition> amd64` (03 IN-20). |
| 8 | The quick matrix with the four entries, the disk question and the partition menu saved (09 MX-16). |
| 9 | `docs/PROCESS.md` sec. 5: the public address may appear, the personal one never. |

| Evidence |
|---|
| T: unit tests; the quick matrix with its screens; the full matrix. H: the four entries on the hardware checklist |

### D10.11 The doctor reports pending packages (1.0.2)

After 1.0.1 (decision of the project owner, 2026-11-02; numbered D10.10 when ordered,
renumbered when the installer entries took D10.10).

| Field | Content |
|---|---|
| Read | 03 ST-05, ST-12, ST-19; 09 sec. 5; `evidence/D10.9.md` sec. 4 |
| Files | 03, 09, the plan, `evidence/D10.9.md`; `tools/setup/steps/apt.zig`, `tools/doctor/checks/base.zig` and their tests |
| Closes | - |
| Security | SC-05 |

| # | Task |
|---|---|
| 1 | The `apt` step installs a listed `zethro-*` package the system lacks, from the `zethro` source (03 ST-19). |
| 2 | The doctor checks the listed Zethro packages and reports each pending package (09 sec. 5). |
| 3 | `evidence/D10.9.md` sec. 4: the cause corrected. |

| Evidence |
|---|
| T: unit tests; the quick matrix; the full matrix, the updated cells with `zethro-doc` |

### D10.12 The test host's findings (1.0.2)

From the desktop install on the test host, a laptop with a second operating system on its
first internal disk (decisions of the project owner, 2026-11-02; overnight mode).

| Field | Content |
|---|---|
| Read | 03 ST-17, ST-18, IN-17 to IN-23; 04 LY-02, LY-04 to LY-11; 05 ED-04, DV-01; 07 sec. 2 to 4; 09 sec. 4, sec. 5, MX-18 |
| Files | 03, 04, 05, 07, 09, 01, REQUIREMENTS, the plan, `tests/hardware.md`; `tools/setup/efi.zig`, `steps/apt.zig`, `steps/desktop.zig`, `steps/boot.zig`, `steps/hardening.zig`, `steps/editors.zig`, `tools/doctor.zig`, `doctor/checks/resources.zig`, `doctor/checks/tools.zig`, `tools/theme_gen.zig`, `tools/pkg.zig`, `tools/imagefiles.zig`, `tools/remote.zig`; `conf/preseed/` (`questions.sh`, `lastnote.sh`, `encrypt.sh`, `disk.sh`, `passphrase.sh`, `sshkey.sh`, `zethro.templates`), `conf/systemd/zethro-setup.service`, `conf/lightdm/`, `conf/xfce/`, `conf/grub/`, `conf/sysctl.d/`, `conf/shell/`, `tests/matrix/` and their tests |
| Closes | - |
| Security | SC-01, SC-05 |

| # | Task |
|---|---|
| 1 | The boot order built from the entries that exist, Zethro first; a failed step leaving the later ones to run (03 ST-18, ST-17). |
| 2 | The boot order checked after a real reboot in every UEFI fresh cell; the installer's last screen naming the firmware when the drive is not the first (09 MX-18; 03 IN-23). |
| 3 | The greeter after stage 2 with a progress line on the screen; no greeter started by apt; `/etc/skel` seeded (04 LY-08, LY-09; 03 ST-20). |
| 4 | The console quiet, the firewall's drops in the journal alone (07 HD-17). |
| 5 | The greeter's session ended once the user's is up (04 LY-10). |
| 6 | Blueman's applet out of the session (04 LY-07). |
| 7 | The desktop's idle memory on hardware, 1300 MiB, measured 1267, judged by the doctor (R-BASE-03). |
| 8 | The doctor under 3 seconds, the examples behind `--full` (09 sec. 5). |
| 9 | `/usr/sbin` in the user's `PATH` (05 ED-04). |
| 10 | The panel's reboot notice item removed (07 sec. 3). |
| 11 | The hardware checklist's H-14 to H-25, the expected kernel warnings among them (`tests/hardware.md`). |
| 12 | The menu button with the Zethro mark and an accent ring on hover (04 LY-11). |
| 13 | `Go Back` in Zethro's questions returning to the question before (03 IN-22). |

Decisions of the project owner on the builder decisions of `evidence/D10.12.md` 3.2
(2026-11-02, on the merge):

| # | Decision |
|---|---|
| 1 | `Go Back` stays as built: question 4 asks again, Debian's questions 1 to 3 keep the installer's menu (3.2 item 7). |
| 2 | R-SEC-03 is amended to the shell login message; `xfce4-genmon-plugin` leaves `desktop.list` at the next pool lock regeneration, in 1.0.2 (3.2 item 5). |
| 3 | 1300 MiB stands (3.2 item 4). |
| 4 | The three guards are accepted; H-15 decides on seeding (3.2 item 1). |
| 5 | Five seconds stands until H-17 (3.2 item 2). |
| 6 | Accepted; the adapter unit is a later increment (3.2 item 3). |
| 7 | Accepted; H-22 confirms (3.2 item 6). |
| 8 | Accepted (3.2 item 8). |

| Evidence |
|---|
| T: unit tests; the quick matrix; the full matrix. H: the checklist's H-14 to H-25 on the test host |

### D10.13 zethro-verify (1.0.2)

Stacked on D10.12 (decision of the project owner, 2026-11-02). The project owner wrote
`tools/verify/main.zig`, a verifier of `SHA256SUMS`, its detached signature and `InRelease`
against the pinned release key, built and tested on Zig 0.17; this increment wires it in.
Decisions of the project owner, 2026-11-02: the verifier is a package of its own,
`zethro-verify`, `amd64`, with its manual page, on both editions; `zethro-keyring` stays
architecture `all` with no binary; the verifier answers `--help`; no published binary before
1.0.2, the download page names both ways to verify; the binary key is accepted.

| Field | Content |
|---|---|
| Read | 02 PK-16; 05 DV-03; 08 sec. 3, RP-04, RL-08, RL-09 |
| Files | 02, 05, 08, the plan, `site/download.md`; `tools/verify/` (split for CS-04, lint findings, `--help` and the binary key), `tools/pkg.zig`, `pkg_files.zig`, `image.zig`, `image_build.zig`, `verify.zig`, `release.zig`, `doctor/checks/tools.zig`, `sign_test.zig`; `conf/man/zethro-verify.1`, `conf/packages/server.list`; `build.zig`, `build_pkg.zig`, `build_matrix.zig`, `build_release.zig` |
| Closes | - |
| Security | SC-01, SC-03, SC-07 |

| # | Task |
|---|---|
| 1 | The package `zethro-verify`, `amd64`, `/usr/bin/zethro-verify` and `zethro-verify(1)`, in the pool of both images and in `server.list` (08 RP-10). |
| 2 | The lint findings of the file cleared, `--help` added, the binary key accepted, nothing else changed. |
| 3 | Tests from the file's test block, and fixtures signed with the rehearsal key, never the release key. |
| 4 | `release-verify` runs it on each image with the downloaded key and the pin of `conf/repo.zon` (08 RL-08). |
| 5 | The download page names it beside `gpgv`. |
| 6 | The doctor checks its manual page and `--help` (05 DV-03). |

| Evidence |
|---|
| T: unit tests; the quick matrix; the full matrix |

### D10.14 The verifier published beside the images (1.0.2)

Stacked on D10.13, branched from `main` (decision of the project owner, 2026-11-02). A download
is checked with the tool the release ships, and the release signature covers that tool.

| Field | Content |
|---|---|
| Read | 08 RP-10, RL-05, RL-08, RL-12, WS-02; 05 DV-03 |
| Files | 08, the plan, `site/download.md`, `conf/man/zethro-verify.1`; `tools/stage.zig`, `verify.zig`, `sign_run.zig`, `site.zig`, `release.zig` and their tests; `build.zig`, `build_release.zig` |
| Closes | - |
| Security | SC-01, SC-03, SC-07 |

| # | Task |
|---|---|
| 1 | `zig build release` copies the static `zethro-verify` for amd64 into `images/<release>/` as `zethro-verify-<release>-amd64` and lists it in `SHA256SUMS` (08 RL-05). |
| 2 | `release-adopt` checks the staged binary against the signed sums, `release-verify` fetches it like an image, checks its checksum, and runs that copy on the images with the pin of `conf/repo.zon` (08 RL-08, RL-12). |
| 3 | The download page and `zethro-verify(1)` say the binary is published beside the images and how to check it with `gpgv` first. |
| 4 | Tests: the release layout lists the binary, `SHA256SUMS` contains it, `release-verify` refuses a wrong checksum. |

| Evidence |
|---|
| T: unit tests; the quick matrix; the full matrix from a fresh clone |

### D10.15 Upgrade from 1.0.1 (1.0.2)

Branched from `main`. The cells "from the previous release" install the 1.0.1 test images,
built from the tag `v1.0.1`, and upgrade them to the current tree through a loopback repository,
the one the runner's file server already serves; the owner's answers, the local files and the
firewall are checked unchanged.

| Field | Content |
|---|---|
| Read | 09 MX-10, MX-12, MX-18; 03 ST-03; 07 FW-01; 08 ZU-01 to ZU-07 |
| Files | 09, the plan; `conf/matrix.zon`; `tests/matrix/`; `tools/remote.zig`, `expect.zig`, `previous.zig`, `upgrade_test.zig`; `build_matrix.zig` |
| Closes | - |
| Security | SC-01, SC-04 |

| # | Task |
|---|---|
| 1 | `conf/matrix.zon` names `v1.0.1`; the six cells of the previous release install its test images (09 MX-12). |
| 2 | The previous repository holds the tree's packages at the test version `<version>+t1`, with a keyring of the previous release's test key, since the tree's version is the tag's (09 MX-12). |
| 3 | After the upgrade the cell runs the doctor, whose expected lines are the fresh install's (09 MX-18). |
| 4 | Checks `keep save` before and `keep verify` after: the answers of the install, `/etc/zethro/local`, the firewall files and the doctor's firewall line, unchanged (09 MX-18). |
| 5 | Tests: the expectation file of `uefi-server-2g-encrypted-dhcp-previous`; a unit test that its doctor lines equal the fresh cell's. |

| Evidence |
|---|
| T: unit tests; the quick matrix; the full matrix from a fresh clone |

### D10.16 Findings H-26 to H-29 and the menu icon (1.0.2)

Branched from `main` (decisions of the project owner, 2026-11-03).

| Field | Content |
|---|---|
| Read | 04 LY-07, LY-11; 07 sec. 3, HD-17; 03 ST-15; 02 PK-11; 09 sec. 3, sec. 5 |
| Files | 02, 03, 04, 07, 09, 01, the plan, `tests/hardware.md`, the administrator guide, `README.md`, `SECURITY.md`; `conf/icons/`, `conf/xfce/whiskermenu-7.conf`, `conf/packages/server.list`, `conf/preseed/` (`late.sh`, `cmdline.sh`), `conf/unattended-upgrades/`; `tools/setup/step.zig`, `steps/{desktop,icons,hardening,security,boot}.zig`, `tools/doctor/` (`checks/hardening.zig`, `checks/security.zig`, `table.zig`), `tools/image_build.zig`, `build_data.zig`; `tests/matrix/parts/forbids.part` |
| Closes | - |
| Security | SC-05, SC-10 |

| # | Task |
|---|---|
| 1 | The menu icon: `zethro-menu` in hicolor, seven PNG sizes and the SVG, managed files of the step `desktop`; the Whisker button names it, no text; one test that the files are in the step's list and the panel's file names the icon (04 LY-11). |
| 2 | H-27: `blueman-mechanism.service` disabled at boot, never masked; one doctor check that no Blueman unit is enabled at boot (04 LY-07; 07 HD-18). |
| 3 | H-28: the late command writes `quiet splash loglevel=3` at install and runs `update-grub`; every cell forbids a unit line on the console (03 IN-24; 09 sec. 3). |
| 4 | H-29: `unattended-upgrades` leaves both editions, apt's two timers masked, the rule written in the spec; one doctor check that `zethro-update` is the only updater (07 UP-01). |
| 5 | H-26: the checklist records the fixed 2 GiB swap inside the encrypted volume; no change, sizing by the memory a later row. |

| Evidence |
|---|
| T: unit tests; the quick matrix; the full matrix from a fresh clone |

### D10.17 The custom partitioning entries, free space only (1.0.2)

Branched from `main` (decisions of the project owner, 2026-11-03).

| Field | Content |
|---|---|
| Read | 03 sec. 1, sec. 2, IN-01, IN-18; 09 sec. 2, sec. 3, MX-11, MX-16 |
| Files | 03, 09, the plan, `tests/hardware.md`, `tests/matrix/README.md`; `conf/preseed/` (`custom.sh`, `disk.sh`, `passphrase.sh`, `questions.sh`, `summary.sh`, `cryptroot.sh`, `country.templates`, `zethro.templates`, the two custom recipes); `tools/space.zig`, `tools/layout.zig`, `tools/disks.zig`, `tools/installer.zig`, `tools/imagefiles.zig`, `tools/image_build.zig`, `tools/expect.zig`, `tools/phases.zig`, `tools/runner.zig`, `tools/matrix.zig`, `tools/qemu.zig`, `tools/remote.zig`, `tools/cells.zig`, `build_matrix.zig`, `build_data.zig` and their tests; `tests/matrix/`; `evidence/D10.17.md` |
| Closes | - |
| Security | SC-01, SC-05, SC-08 |

| # | Task |
|---|---|
| 1 | H-31, critical: the custom entries never propose over a partition that exists: the largest free space only, an EFI system partition that exists reused, `/boot` and the root made in the free space; under 20 GB a plain refusal; the passphrase asked before anything is written; a summary before the write that lists every partition to be created and says that no existing partition is changed (03 IN-18). |
| 2 | The keep cell: a disk made before the install with a recovery partition, an EFI system partition, an NTFS-typed partition, a gap and a second recovery partition; after the install the four are as they were, the new partitions sit in the gap, the system boots (09 MX-20). |
| 3 | H-34: each image shows its own edition's install and custom partitioning entries, one test per image (03 sec. 1). |
| 4 | H-30: the country step's short list: United States, Romania, Switzerland, the countries of Europe by name, other; one template, one test (03 IN-25). |
| 5 | The text of the custom partitioning paragraph of the download page, shown to the project owner; no site change before the owner approves it. |

| Evidence |
|---|
| T: unit tests; the quick matrix; the full matrix from a fresh clone; the tables before and after of the keep cells |

### D10.18 The country screen (1.0.2)

Branched from `main`. A regression of D10.17 found on hardware check H2: after the language,
the screen is drawn wrong and the installer falls to its main menu (decisions of the project
owner, 2026-11-04).

| Field | Content |
|---|---|
| Read | 03 IN-06, IN-25; 09 sec. 2, MX-11, MX-16, MX-20; STANDARD CF-05 |
| Files | 03, 09, STANDARD, the plan, `tests/hardware.md`, `tests/matrix/README.md`; `conf/preseed/country.templates`; `tools/imagefiles.zig`, `tools/image_build.zig`, `tools/image_test_values.zig`, `tools/cells.zig`, `tools/lint.zig`, `build_matrix.zig` and their tests; `tests/matrix/`; `evidence/D10.18.md` |
| Closes | - |
| Security | SC-01 |

| # | Task |
|---|---|
| 1 | The cause from the known good, `75bba47`, with D10.17's three groups applied in order, H-30, H-34, the partitioning; a screenshot before and after. |
| 2 | The language and country screens as in 1.0.1, the short list of IN-25 kept (03 IN-25). |
| 3 | One cell per image that preseeds neither language nor country and drives those two screens, graphically if the matrix can, then goes on as the fresh cell (09 MX-21). |
| 4 | H-35 recorded, not worked on (`tests/hardware.md`). |

| Evidence |
|---|
| T: unit tests; the quick matrix; the full matrix from a fresh clone; the new cell failing on the folded template; the two screenshots |

### D10.19 Support intake (1.0.2)

Branched from `main`, text only: no image, no installer, no matrix beyond the lint (decision of
the project owner, 2026-11-04).

| Field | Content |
|---|---|
| Read | PROCESS sec. 2 rules 15 and 16, sec. 5; the site's `index.md` for the register |
| Files | `docs/execution_plan.md`, `.github/ISSUE_TEMPLATE/install-problem.yml`, `.github/ISSUE_TEMPLATE/running-system-problem.yml`, `.github/ISSUE_TEMPLATE/security-concern.yml`, `.github/PULL_REQUEST_TEMPLATE.md`, `.github/workflows/stale.yml`, `SECURITY.md`, `SUPPORT.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `evidence/D10.19.md` |
| Closes | - |

| # | Task |
|---|---|
| 1 | Three issue forms: install problem and running system problem, each asking for the release and the doctor output; security concern, which points to `SECURITY.md` and asks for no details. |
| 2 | `SECURITY.md`, `SUPPORT.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md` and the pull request template in the site's register; reports to `security@zethro.pro`, support to `support_os@zethro.pro`. |
| 3 | `stale.yml`: stale after sixty days without activity, closed fourteen days later, pull requests excluded. |
| 4 | The history of the repository searched, read only, for the forbidden words and for secrets; each hit recorded, the history not changed. |

| Evidence |
|---|
| U: the lint over the tree |
| I: the history search of task 4 |

### D10.20 The custom path is the partitioner (1.0.2)

Branched from `main`, after the plan's revision 79. Findings H-38 and H-40 of the test host
(decisions of the project owner, 2026-11-04).

| Field | Content |
|---|---|
| Read | PROCESS rules 15, 16; 03 sec. 1, sec. 2, IN-06, IN-10, IN-18, IN-21; 09 sec. 2, sec. 3, MX-11, MX-16, MX-20 |
| Files | PROCESS, 03, 09, the plan, `CONTRIBUTING.md`, `docs/guides/install.md`, `tests/hardware.md`, `tests/matrix/README.md`; `conf/preseed/` (`custom.sh`, `disk.sh`, `questions.sh`, `passphrase.sh`, `encrypt.sh`, `prepare.sh`, `summary.sh`, `cryptroot.sh`, `test.cfg`, `zethro.templates`, the crypto recipe); `tools/preseed_custom.zig`, `tools/question_audit.zig`, `tools/installer.zig`, `tools/imagefiles.zig`, `tools/image_build.zig`, `tools/image_test_values.zig`, `tools/image.zig`, `tools/expect.zig`, `tools/expect_phase.zig`, `tools/phases.zig`, `tools/runner.zig`, `tools/layout.zig`, `tools/cells.zig`, `tools/lint.zig`, `tools/lint_names.zig`, `tools/lint_repo.zig`, `tools/lint_zig.zig`, `tools/disks.zig`, `build_matrix.zig`, `build_data.zig` and their tests, without `tools/space.zig`; `tests/matrix/`; `evidence/D10.20.md` |
| Closes | - |
| Security | SC-01, SC-05, SC-08 |

| # | Task |
|---|---|
| 1 | H-38: the six questions, then the partitioner with the disk as it is, nothing proposed, nothing written, no passphrase asked; its guided choice for the largest free space, the free space recipe of D10.17, and the by hand choices; a passphrase at the encrypted volumes step, the moment the table is first written; the install from `Finish partitioning`; the rule in 03 IN-18; PROCESS rule 15 gains the sentence on the copyright holder's name. |
| 2 | H-40: the custom path preseeds no answer of the partitioner, no confirmation, no recipe choice, no passphrase; `Escape` and `Go Back` as in the plain installer. |
| 3 | Cells: the two keep cells drive the partitioner, the guided recipe, the passphrase where it is asked; a new cell by hand, an EFI system partition, `/boot`, an encrypted volume with root and swap, manual reachable and no loop; in all three the four existing partitions keep their hashes and their table entries are byte equal before and after. |
| 4 | The private name check in any letter case in every file kind it scans; `tools/installer_test.zig` without the private host name; the line in `CONTRIBUTING.md`. |

| Evidence |
|---|
| T: unit tests; the quick matrix; the full matrix from a fresh clone with `-Drelease-key` |

### D10.21 The core limit (1.0.2)

Branched from `main` at revision 81. Closes the row KRNL-5820 (`evidence/D10.20.md` sec. 5;
decision of the project owner).

| Field | Content |
|---|---|
| Read | PROCESS rule 16; STANDARD CF-03, CF-04; 03 ST-14; 07 sec. 4, HD-02, HD-19 |
| Files | REQUIREMENTS, STANDARD, 03, 07, the plan, `docs/guides/admin.md`; `tools/setup/steps/hardening.zig`, `tools/doctor/checks/hardening.zig`, `tools/doctor/table.zig`, `tools/doctor.zig`; `evidence/D10.21.md` |
| Closes | R-SEC-11 |
| Security | SC-01, SC-05, SC-08 |

| # | Task |
|---|---|
| 1 | The step `hardening` appends the core limit line to `/etc/security/limits.conf`, keeps its drop-in, and the drop-in sorts after the files the packages ship (HD-19). |
| 2 | The doctor checks the hard core limit of a login shell, R-SEC-11. One test on the step, one on the check. |
| 3 | The audit scores per cell recorded. |

| Evidence |
|---|
| T: unit tests; the quick matrix; the full matrix from a fresh clone with `-Drelease-key` |

### S-01 The security review before the tag (1.0.2)

Branched from `main` after H-46. A read-only review of what Zethro adds to Debian ranked 36
findings by what an attacker gains; this increment takes the ten placed before the tag, the
rows S-03c to S-36 of sec. 1 the rest (decision of the project owner).

| Field | Content |
|---|---|
| Read | PROCESS rule 16; 03 sec. 2 and 3; 06; 07; 08 sec. 3, 4 and 6 |
| Files | 03, 06, 07, 08, 09, the plan, `docs/RELEASING.md`; `tools/setup/steps/{editors,network,options}.zig`, `tools/doctor.zig`, `tools/doctor/checks/tools.zig`, `tools/imagefiles.zig`, `tools/disks.zig`, `tools/sign.zig`, `tools/sign_run.zig`, `tools/verify.zig`, `tools/verify/clear.zig`, `tools/repo_cmd.zig`, `tools/update/run.zig`, `build.zig`, `build_pkg.zig`, `build_release.zig` and their tests; `evidence/S-01.md` |
| Closes | - |
| Security | SC-01, SC-02, SC-03, SC-08, SC-10 |

| # | Task |
|---|---|
| 1 | Findings 1 to 10 in rank order, one commit each: the test that fails first, then the smallest fix. Finding 9: the one line; the rest is row S-09b. Finding 10: apt's exit status is an error with its reason. |
| 2 | Findings 3 and 7, inferred in the review: proved or disproved by reading, the proof in the evidence. |
| 3 | The chapters: each claim the review lists as unproved put as the code has it, one commit. |

| Evidence |
|---|
| T: unit tests and the lint; the quick and the full matrix, run after this increment's report |

### D20.x Release 2.0

Live image with Calamares (R-INST-06), the Zethro Core preinstalled (R-RT-03), tuned
kernel editions (R-RT-02). Divided into increments when 1.0 has shipped and the Core's
own plan exists.

## 5. Coverage

| Area | Requirement: closed by |
|---|---|
| BASE | 01: D01.1; 02: D01.1; 03: D03.1; 04: D08.2; 05: D08.2; 06: D02.2 |
| INST | 01: D06.1; 02: D02.1; 03: D02.1; 04: D02.1; 05: D06.1; 06: D20.x |
| DESK | 01: D03.1; 02: D03.2; 03: D03.1; 04: D03.1; 05: D03.2; 06: D08.2 |
| TOOL | 01: D02.2; 02: D04.1; 03: D04.1; 04: D04.1; 05: D04.1 |
| NET | 01: D02.1; 02: D02.2; 03: D02.1; 04: D02.1; 05: D02.1 |
| SEC | 01: D02.2; 02: D05.1; 03: D02.2; 04: D05.1; 05: D02.2; 06: D05.1; 07: D08.2; 08: D07.2; 09: D01.1; 10: D10.1; 11: D10.21 |
| PIPE | 01: D01.2; 02: D07.1; 03: D01.2; 04: D07.1; 05: D07.2; 06: D10.2; 07: D09.1 |
| DOC | 01: D01.1; 02: baseline; 03: D09.1; 04: D01.1 |
| RT | 01: D10.1; 02: D20.x; 03: D20.x |

## 6. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version; states and tasks changed with D01.1 and D01.2 without a revision of their own |
| 2 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). Sizes; D02.2, D06.1, D08.1 wording |
| 3 | 2026-10-18 | Owner answers to review round 1 (`evidence/docs-review-1.md` sec. 4). D06.1 task 1, D08.1 Closes |
| 4 | 2026-10-18 | D01.2 accepted (merged); D02.1 in progress |
| 5 | 2026-10-18 | D02.1 task 6 and Files: Pool of IN-07, by decision of the project owner (D02.1) |
| 6 | 2026-10-18 | D02.1 Files: step `grub` (ST-07, ST-08), `pkg` |
| 7 | 2026-10-18 | D02.1 `review` |
| 8 | 2026-10-18 | D06.1 task 4: the rest of the NP-01 migration |
| 9 | 2026-10-18 | D08.1 task 1: the second boot of the UEFI cells (ST-07) |
| 10 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). Sizes in working time |
| 11 | 2026-10-18 | Repository hygiene. Citations of the standard and the process follow their new files |
| 12 | 2026-10-18 | D02.1 accepted (merged); D02.2 in progress and its files |
| 13 | 2026-10-18 | D02.2 `review` |
| 14 | 2026-10-18 | D02.2 files: the `nftables.service` drop-in (owner answers to D02.2) |
| 15 | 2026-10-18 | D02.2 accepted (merged); D03.1 in progress and its files |
| 16 | 2026-10-18 | D08.1 task 2, the connection log of every cell (decision of the project owner, D03.1) |
| 17 | 2026-10-18 | D05.1 task 4, the desktop reboot notice (decision of the project owner, D03.1) |
| 18 | 2026-10-18 | D03.1 `review`; its files |
| 19 | 2026-10-18 | D08.1 task 3, Super+L on the hardware checklist (decision of the project owner, D03.1) |
| 20 | 2026-10-19 | D08.1 task 3 withdrawn: the quick desktop cell presses Super+L over QMP and sees the lock (E, D03.1) |
| 21 | 2026-10-19 | D03.1 accepted (merged); the runner speed task, `dev/runner-speed`, before D03.2: 09-testing MX-03 (decision of the project owner) |
| 22 | 2026-10-19 | The runner speed task accepted (merged); D03.2 in progress |
| 23 | 2026-10-19 | D03.2 `review` |
| 24 | 2026-10-23 | D03.2 accepted (merged); D04.1 in progress |
| 25 | 2026-10-23 | D04.1 `review` |
| 26 | 2026-10-23 | D05.1 in progress, from `dev/D04.1` before D04.1 is merged (instruction of the project owner) |
| 27 | 2026-10-23 | D05.1 `review`; its Files row names what the owner's answers added |
| 28 | 2026-10-23 | D04.1 and D05.1 accepted (merged); D06.1 in progress |
| 29 | 2026-10-23 | D06.1 tasks, files and evidence by the decisions of the project owner (D06.1) |
| 30 | 2026-10-23 | D06.1 screenshot cells to D08.1 task 3; GRUB font from DejaVu Sans, D08.1 task 4; D06.2, the static network cells (decisions of the project owner on D06.1) |
| 31 | 2026-10-23 | D06.1 `review`; R-DESK-06 closed by D08.1 with its screenshot cells |
| 32 | 2026-10-23 | D06.1 accepted (merged); D06.2 in progress |
| 33 | 2026-10-23 | D06.2 tasks 2 and 3 and its files, by the decisions of the project owner (D06.2) |
| 34 | 2026-10-24 | D06.2 `review` |
| 35 | 2026-10-24 | D06.2 task 4, SH-04 in the 4-CPU cells (decisions of the project owner on D06.2); in progress |
| 36 | 2026-10-24 | D06.2 `review` |
| 37 | 2026-10-24 | D06.2 accepted (merged); D07.1 in progress |
| 38 | 2026-10-24 | D07.1 split: D07.1 packages, signed repository, keyring, apt verification, reproducible images; D07.2 `zethro-update` with undo and the update cell (decisions of the project owner, D07.1) |
| 39 | 2026-10-24 | D07.1 Files as built |
| 40 | 2026-10-28 | D07.1 task 7 and Files by the decisions of the project owner on D07.1: the mirror redirect, the pool in every image, B19 |
| 41 | 2026-10-29 | D07.1 `review` |
| 42 | 2026-10-29 | D07.1 accepted (merged); D07.2 in progress |
| 43 | 2026-10-29 | D07.2: the update cell from the branch's own image to a test version, its evidence line (decision of the project owner, D07.2) |
| 44 | 2026-10-29 | D07.2 `review` |
| 45 | 2026-10-29 | D07.2 accepted (merged); D08.1 in progress |
| 46 | 2026-10-29 | D08.1 split into D08.1, the full matrix and the nightly report, and D08.2, screenshots, GRUB font and hardware checklist (decisions of the project owner, D08.1) |
| 47 | 2026-10-29 | D08.1 `review` |
| 48 | 2026-10-29 | The state `accepted-pending`; D08.1 `accepted-pending`, D08.2 in progress from `dev/D08.1` (overnight mode) |
| 49 | 2026-10-29 | D08.2 `review` |
| 50 | 2026-10-29 | D08.2 `accepted-pending`; D09.1 in progress from `dev/D08.2` (overnight mode) |
| 51 | 2026-10-29 | D09.1 `review` |
| 52 | 2026-10-29 | D09.1 `accepted-pending`; D10.1 not started, blocked on the project owner's decisions of `evidence/D10.1.md` (overnight mode) |
| 53 | 2026-10-29 | D08.1, D08.2, D09.1 accepted (merged); D10 split into D10.1, the Core's needs, the security options, the installer's questions and the 1.0 documents, D10.2, the release tooling rehearsed with test values, and D10.3, the release (decisions of the project owner, D10); D10.1 in progress |
| 54 | 2026-10-29 | D10.1 stopped by PROCESS rule 12: the options cell failed three times, the fourth fix committed but not run (`evidence/D10.1.md` sec. 7); D10.2 in progress from `dev/D10.1` (overnight mode) |
| 55 | 2026-10-29 | D10.2: the tooling and the rehearsal but `zig build release` as one command, which waits for D10.1's options cell (`evidence/D10.2.md` sec. 7); D10.3 waits for the project owner's key, address and mirror |
| 56 | 2026-10-30 | D10.1 stopped again by PROCESS rule 12 after the fourth run of the options cell, the fifth fix not run; D10.4, the build machine, from `dev/D10.2` before D10.3, in review (decisions of the project owner, overnight mode) |
| 57 | 2026-10-30 | D10.1 in review: the options cell passed in run 5, which the project owner allowed, and the full matrix of D10.2's rehearsal passed with all 34 cells (`evidence/D10.1.md`) |
| 58 | 2026-10-30 | D10.2 in review: the rehearsal from a fresh clone, `zig build release` as one command among it, the full matrix with all 34 cells (`evidence/D10.2.md`) |
| 59 | 2026-10-30 | D10.1, D10.2, D10.4 accepted (merged); the repository's address `https://repo.zethro.pro/` in `conf/repo.zon` and RP-04 (decision of the project owner) |
| 60 | 2026-10-30 | D10.3 in progress, size M: the release signed by the project owner through a signing request, the version 1.0.0, the rehearsal with `zsigner`, no mirror for 1.0 (decisions of the project owner) |
| 61 | 2026-10-30 | D10.3 tasks 7 and 8: the Apache-2.0 licence, `NOTICE`, the DCO, the trademark policy; the build host's guide (decisions of the project owner) |
| 62 | 2026-10-30 | D10.5 in progress, release 1.0.1: the Wi-Fi migration and the hardening before the network (decision of the project owner; E, machine H1) |
| 63 | 2026-10-31 | D10.6 in progress, release 1.0.1: the system names itself; H1's findings (decisions of the project owner) |
| 64 | 2026-10-31 | D10.5 and D10.6 accepted (merged); D10.7 in progress: the commands, the updater's two failures, the prompt's git (decisions of the project owner) |
| 65 | 2026-10-31 | D10.7 accepted (merged); D10.8 in progress: the copyright line, the manual pages' authors, the addresses, the custom partitioning entry's name (decisions of the project owner) |
| 66 | 2026-11-01 | D10.8 accepted (merged); the shipped binaries on x86-64-v2 (merged); D10.9 in progress: `zethro-doc`, the copyright files, the favicon, neutral host names (decisions of the project owner) |
| 67 | 2026-11-02 | D10.9 accepted (merged); release 1.0.1 signed, publication waits for the repository's address (`evidence/release-1.0.1.md`); D10.10 in progress, the installer entries; D10.11 planned, the doctor's pending packages (decisions of the project owner) |
| 68 | 2026-11-02 | D10.10 accepted (merged); D10.11 in progress, overnight mode, D10.12 to follow it (decisions of the project owner) |
| 69 | 2026-11-02 | D10.11 in review; D10.12 in progress, size L, stacked on D10.11, overnight mode (decision of the project owner) |
| 70 | 2026-11-02 | D10.12 merged, its eight decisions recorded; D10.13 in review: `zethro-verify`, a package of its own, with `--help`, on both editions (decisions of the project owner); the full matrix on the branch (`evidence/D10.13.md`) |
| 71 | 2026-11-02 | D10.14 opened: the verifier published beside the images and covered by the release signature |
| 72 | 2026-11-02 | D10.15 opened: the upgrade from a real 1.0.1 in the matrix |
| 73 | 2026-11-03 | D10.16 opened: the menu icon and the findings H-26 to H-29 of the test host (decisions of the project owner) |
| 74 | 2026-11-03 | D10.17 opened: the custom partitioning entries into free space only, the editions' own entries, the country list (decisions of the project owner) |
| 75 | 2026-11-04 | PROCESS rule 16, the code rules; the row KRNL-5820 for the intermittent audit result in two desktop cells, cause unknown (decisions of the project owner) |
| 76 | 2026-11-04 | D10.18 opened: the country screen, a regression of D10.17, and the language cells (decisions of the project owner) |
| 77 | 2026-11-04 | The row console-line for the doctor line lost on the console in the options cell (decision of the project owner) |
| 78 | 2026-11-04 | D10.19 opened: support intake, text only (decision of the project owner) |
| 79 | 2026-11-04 | D10.11 to D10.19 accepted; D10.3 closes with release 1.0.2, 1.0.1 being verified against its address (`evidence/release-1.0.1.md` sec. 6); D10.3 task 7 amended, no Developer Certificate of Origin; the seven decisions of `evidence/D10.19.md` sec. 6 settled, the second by that amendment; the copyright holder's name in `NOTICE` and the copyright lines is not a private person; KRNL-5820 and console-line stay planned (decisions of the project owner) |
| 80 | 2026-11-04 | D10.20 opened: the custom path is the partitioner, H-38, H-40, the lint's private names (decisions of the project owner) |
| 81 | 2026-11-05 | D10.20 `review`; the row KRNL-5820 gains its cause (`evidence/D10.20.md` sec. 5) |
| 82 | 2026-11-05 | D10.21 opened: the row KRNL-5820 becomes an increment, the core limit, R-SEC-11 (decision of the project owner) |
| 83 | 2026-11-05 | D10.20 and D10.21 `accepted` (decision of the project owner) |
| 84 | 2026-11-14 | S-01 opened and `review`: the security review before the tag; its findings 11 to 36 and two remainders as rows S-03c to S-36 (decision of the project owner) |
| 85 | 2026-11-15 | S-01 and H-50 `accepted`; the rows H-51, the lid switch without input events on one laptop model, and faillock-notes (decisions of the project owner) |
