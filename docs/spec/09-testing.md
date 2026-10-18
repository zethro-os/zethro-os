# 09 Testing

Specification chapter 9. Revision 3, 2026-10-18. Depends on: 01-overview, 03-installer,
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
| CPUs, memory | 2 and 2 GiB; 8 and 8 GiB |
| Encryption | on, off |
| Network | DHCP; static through netplan |
| Update path | fresh; from the previous release |

Quick matrix for `check`: UEFI server 2 CPUs encrypted DHCP fresh; BIOS desktop 8 CPUs plain
static fresh. Full matrix nightly: every combination that makes sense (40 cells), 3 hours on
the build machine.

Known gaps, by decision of the project owner in D01.2: the quick matrix is UEFI server and
BIOS server, plain disk, DHCP, fresh. Encrypted cells enter with D06.1, which verifies the
encryption path (an encrypted disk asks its passphrase at every boot); desktop cells enter
with D03.1, which builds the desktop edition. Until D02.2 brings `zethro-doctor`, the SSH
phase of a cell reads the edition and stage files instead of running the doctor.

## 3. Expectation files

One per cell, under `tests/matrix/`, in the format of the Zethro kernel project (`expect`,
`end`, `forbid`, `allow`, `timeout`), matched against the serial console of the installer
and the first boot, then against the doctor's output over SSH. Built-in forbids: `error:`,
`failed`, `Traceback`, `segfault`, `apparmor="DENIED"` outside the allowed list.

The runner is `tools/matrix.zig`: starts QEMU with an argument vector, a private copy of the
firmware variables, a fresh disk, the image on a virtual CD, serial to a file; answers
nothing (the preseed does); connects over SSH with a test key the preseed installs; runs the
doctor; takes screenshots over QMP when the cell asks; writes `zig-out/test/<cell>.log`.

## 4. Hardware checklist

Per release, on three machines of different vendors (one laptop with Wi-Fi), from a USB
stick: boot the image on UEFI with Secure Boot on; install with encryption; first boot
completes; Wi-Fi, sound, Bluetooth, display scaling, suspend and resume, printing to a
network printer; the doctor passes; `zethro-update` from the previous release. Results in
`tests/hardware.md` with the machine models.

## 5. `zethro-doctor`

One check per requirement that a running system can verify; one line each:
`ok  R-NET-02 ifconfig present` or `FAIL R-SEC-05 unexpected listener 0.0.0.0:111 rpcbind`.
Exit status 1 on any failure, 2 on warnings only. Checks are functions in
`tools/doctor/checks/*.zig`, registered in a table with the requirement ID; the table is the
coverage list, and `zig build check` fails if a requirement marked T up to the current
release has no check.
