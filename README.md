# Zethro OS

Zethro OS is a Debian-based desktop and server system: minimal, secure by default, familiar
to a person who uses a mouse, with a considered visual design, and complete for a developer
at first boot. One tool per job. Everything built, tested and published by an automated
pipeline. It is the host system of Zethro Core, specified in its own repository.

Licence of own files: Apache-2.0, see `LICENSE` and `NOTICE`; the artwork of `theme/`
carries its own terms (`theme/LICENSES`). The names and marks are the project owner's
(`docs/TRADEMARK.md`). Debian and the packages it ships keep their own licenses.

## State

Release 1.0 in preparation: releases 0.1 to 0.9 are built (`docs/execution_plan.md`, the
status table); 1.0 adds what the Zethro Core needs, the security options, and the
release itself. Build and test with `zig build` (`docs/BUILD.md`).

## In one paragraph

Debian 13 stable underneath, untouched: its kernel, its security updates, its package tools.
On top: the Xfce desktop with a Zethro dark theme, fonts, icons, wallpaper and boot screen;
a modern shell (zsh with a Starship prompt, suggestions and highlighting); the developer set
(GCC, Python, Zig, git, editors, Midnight Commander); the whole network tool set with netplan
and the classic commands present; a security baseline on from the first boot (firewall
closed, SSH by key, AppArmor, one updater for Debian's security updates, hardened kernel
settings). A two-stage installation: the Debian installer with a Zethro preseed, then the
Zethro setup that finishes the system. Images are built reproducibly, boot-tested in QEMU, and
published with signatures by the pipeline.

## Documents

| Document | Content |
|---|---|
| `docs/REQUIREMENTS.md` | What the system must be: sources, decisions, releases, requirements |
| `docs/spec/` | The specification, chapters 01 to 09 |
| `docs/execution_plan.md` | Increments with tasks, evidence and the requirements each closes |
| `docs/STANDARD.md` | Standard for scripts, configuration and Zig tools |
| `docs/BUILD.md` | Building and testing on the build machine |
| `docs/RELEASE-NOTES-1.0.md` | Release 1.0: what it is, what changed in 1.0.1 and 1.0.2, its limits, checking a download |
| `docs/guides/` | The install, user and administrator guides |
| `SECURITY.md` | Supported releases, reporting a weakness, checking a download |
| `CONTRIBUTING.md` | Change workflow |
| `docs/PROCESS.md` | Working instructions for implementing an increment |
| `evidence/` | One file per increment: what was run and what it showed |

## Heritage

The Zethro kernel documents (capability-based microkernel, Zig) are the design heritage of
the project and live in the `zethro` repository. Their security checklist, release discipline
and working rules continue here unchanged.
