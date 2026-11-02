# 01 Overview

Specification chapter 1. Revision 8, 2026-11-02.

What Zethro OS is made of, where each question is answered, the error policy, the budgets
and the conventions every chapter follows.

## 1. Composition

| Layer | Content | Owner |
|---|---|---|
| Debian 13 stable | Kernel 6.12 LTS, packages, security updates, installer, shim for Secure Boot | Debian; never modified |
| Zethro package set | The locked list of Debian packages per edition (02) | `conf/packages/` |
| Zethro configuration | Netplan, nftables, sysctl, SSH, AppArmor, unattended-upgrades, shell, desktop defaults | `conf/` |
| Zethro theme | Colours, fonts, icons, wallpaper, boot and login screens (04) | `theme/` |
| Zethro tools | `zethro-setup`, `zethro-doctor`, `zethro-update`, in Zig, packaged as Debian packages | `tools/`, `pkg/` |
| Upstream extras | Zig, Lite XL, Starship from their release archives, pinned and checksummed, under `/opt` | `conf/upstream.zon` |
| Pipeline | Image build, QEMU matrix, repository, website | `build.zig`, `tests/`, `site/` |

Two editions from the same build: `desktop` and `server`. The server edition is the desktop
edition without the desktop layer.

## 2. Where each question is answered

| Question | Chapter |
|---|---|
| Which packages, which kernel, which mirror, how the list is locked | 02-base |
| How the system is installed: preseed, first boot, `zethro-setup` | 03-installer |
| Desktop layout, theme, fonts, wallpaper, boot and login screens | 04-desktop |
| Shell, prompt, editors, developer tools, examples | 05-shell-tools |
| Netplan, renderers, tools, SSH, DNS, time | 06-network |
| Firewall, AppArmor, updates, hardening, audit, checklist | 07-security |
| Image build, reproducibility, packages, repository, update tool, website | 08-pipeline |
| Test matrix, expectation files, hardware checklist, `zethro-doctor` | 09-testing |
| Coding standard for scripts, configuration and Zig | `docs/STANDARD.md` |

## 3. Error policy

| Situation | Outcome |
|---|---|
| A package in the list is missing from the mirror | The build fails; nothing is published |
| A checksum of an upstream archive differs | The build fails; nothing is installed |
| `zethro-setup` cannot complete a step | It stops at that step, prints the step name and the command that failed, leaves the system usable, and can be re-run; it never leaves a half-applied security setting (a step is applied whole or not at all) |
| `zethro-doctor` finds a failed check | Exit status 1 with one line per failure; the system keeps running |
| A test of the matrix fails | The image is not published; the failing cell is named in the report |
| A hardening setting breaks a user's need | The setting has a documented relax step in 07-security; it is never silently weaker on the image |

## 4. Budgets

| Budget | Target | Requirement |
|---|---|---|
| Server edition on disk, idle memory | 2560 MiB, 384 MiB | R-BASE-03 |
| Desktop edition on disk, idle memory | 6 GiB, 800 MiB | R-BASE-03 |
| Desktop edition idle memory on hardware | 1300 MiB (measured 1267 MiB, D10.12) | R-BASE-03 |
| Boot to login, reference box | 20 s | R-BASE-04 |
| Stage 1 installation, reference box | 15 min | R-INST-07 |
| Stage 2 (`zethro-setup`), reference box, mirror on the local network | 10 min | R-INST-07 |
| Image build, build machine | 30 min | R-PIPE-08 |
| Full QEMU matrix | 3 h | R-PIPE-03 |
| Lynis hardening index | 80 | R-SEC-06 |

Reference box: a laptop of the class of build host A in `docs/PROCESS.md`, with NVMe storage. A
QEMU cell is not the reference box; a budget marked H is measured on hardware. Build machine:
build host B (`docs/PROCESS.md`); the matrix budget is measured there.

## 5. Conventions

| Topic | Convention |
|---|---|
| Names | Packages and tools `zethro-*`; configuration files `/etc/zethro/`; data `/usr/share/zethro/`; upstream extras `/opt/<name>-<version>` with a `/opt/<name>` link |
| Versions | Zethro OS `MAJOR.MINOR` plus the Debian point release it tracks, for example `1.0 (13.2)` |
| Rule IDs | Chapters number their rules with a prefix (PK-01, FW-03); code and configuration cite them in comments |
| Marks | V: verified in the named Debian or upstream document on the date of the chapter; E: observed in the emulator; K: from working knowledge, to be confirmed by the increment that first depends on it |
| Text | Plain ASCII in documents, configuration and code |

## 6. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version |
| 2 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). |
| 3 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). Build machine |
| 4 | 2026-10-18 | Repository hygiene. Citations follow the new files |
| 5 | 2026-10-18 | Idle memory limits of R-BASE-03, by decision of the project owner (D03.1) |
| 6 | 2026-10-23 | Server disk of R-BASE-03, by decision of the project owner (D04.1) |
| 7 | 2026-11-01 | Sec. 4: the reference box and the build machine by role, by decision of the project owner (D10.9) |
| 8 | 2026-11-02 | Sec. 4: the desktop's idle memory on hardware, 1300 MiB, measured 1267 MiB (D10.12 item 7, decision of the project owner) |
