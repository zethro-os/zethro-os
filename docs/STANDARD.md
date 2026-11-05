# Zethro OS Standard

Revision 14, 2026-11-05. Applies to every own file: Zig tools, shell glue, configuration
files, preseed, packaging, website generator. The Zethro kernel standard is the parent;
this file states what differs for a distribution repository.

| Check | Meaning |
|---|---|
| L | `tools/lint.zig`, part of `zig build check` |
| V | The consumer of the file validates it (`netplan generate`, `nft -c`, `sshd -t`, `apparmor_parser -Q`, `debconf-set-selections --checkonly`, `shellcheck`) |
| T | A test fails |
| R | Review |

## 1. Languages

| ID | Rule | Check |
|---|---|---|
| LG-01 | Zig 0.17.0 exactly, installed under `/opt/zig` by checksum, for every tool. Binaries that ship, the Zethro tools and the installer's `zethro-di`, target x86-64-v2 (`-Dcpu=x86_64_v2`), so Intel processors since 2008 and AMD processors since 2011 run them (SSE4.2, POPCNT); nothing in Zethro's code needs AVX2 (decision of the project owner, 2026-11-01). Exception: the build-machine tools `image`, `matrix` (the runner) and `lint` target x86-64-v3 with the `sha` feature added, so SHA-256 of an image uses the CPU's instructions; they never ship. Every binary in a package or an image, and every other tool, stays plain x86-64-v3 (decision of the project owner, runner speed task). Dependencies outside the Zig standard library are only Debian 13 C libraries, linked dynamically, each named in the chapter that uses it with the package and the reason; no vendored C, no patched C, no C source in this repository beyond what `@cImport` translates. | L |
| LG-02 | POSIX shell (`#!/bin/sh`, dash-compatible) only where Debian expects a script: the preseed's commands (`late_command`, and `partman/early_command` for a question of the installer, 03-installer IN-08; decision of the project owner, D06.1), run by the installer's BusyBox shell, `DEBIAN/postinst`, systemd `ExecStart` lines. Each such script is under 50 lines, calls a Zig tool for anything beyond moving files, and passes `shellcheck` with no warnings. One exception: a session fragment Debian reads only as shell (`/etc/X11/Xsession.d`) may be shell, kept in `conf/xsession/`, under 30 lines, `shellcheck` clean (decision of the project owner, D03.1). A second exception: the login environment Debian reads only as shell (`/etc/profile.d/zethro.sh`) may be shell, kept in `conf/shell/`, under 30 lines, `shellcheck` clean (decision of the project owner, D04.1). | L |
| LG-03 | Python only in `site/` for generation if Zig is impractical there; never on the installed system's path as a Zethro dependency. | R |
| LG-04 | No other language. No Makefile. `zig build` is the only entry point. A Zig version change or a new C library is its own increment with the matrix green before and after. | L |

## 2. Configuration files

| ID | Rule | Check |
|---|---|---|
| CF-01 | Every file `zethro-setup` writes starts with the managed-file header (03-installer ST-03) and cites the chapter rule for each setting in a comment. | L |
| CF-02 | Every file is validated by its consumer before it takes effect; a file with no validator gets a unit test that parses it. | V |
| CF-03 | One setting, one file, under the `.d` directory of its subsystem, so one can be relaxed alone; sort order a number that sorts the file where its effect requires (`50-zethro-*` where nothing else is needed); local overrides `90-local-*`. | R |
| CF-04 | Nothing is edited in place in a Debian-owned file; Zethro adds files next to it. The one exception is the `DSHELL` line of `/etc/adduser.conf` (05-shell-tools sec. 1): adduser 3.152 of Debian 13 reads that file alone and no `.d` directory (V, D02.2), so the default shell of new users has no other place. A second exception: the core limit line at the end of `/etc/security/limits.conf` (07-security HD-19), Debian's text kept (decision of the project owner, D10.21). | L |
| CF-05 | ASCII, LF line endings, no trailing spaces. Prose, code and line-oriented configuration lines are at most 100 columns; a Markdown table row may exceed it. Artwork (SVG), generated output (`docs/brief/*.html`, `theme/out/`) key=value files whose format has no line continuation (`.theme`) and the `Choices` fields of a debconf template, which cdebconf reads from one line, are exempt from the column limit, never from ASCII. | L |

## 3. Zig tools

The kernel standard's rules for layout, naming, errors, comments and tests apply (ZG, ER,
CM, TE sections), with these changes:

| ID | Rule | Check |
|---|---|---|
| ZT-01 | The standard library is used freely; the kernel's `lib` restriction does not apply. | - |
| ZT-02 | A tool takes an explicit allocator at `main` and passes it down; no global allocator. | R |
| ZT-03 | Processes are started with argument vectors through `std.process`; never a shell string. | L |
| ZT-04 | Every path, package name, URL, version and checksum from a configuration file or the network is validated by allow-list before use: package names `[a-z0-9][a-z0-9+.-]*`, versions by the Debian version grammar, URLs `https://` only from the hosts in `conf/upstream.zon` (exact host name; no subdomain match). | T |
| ZT-05 | Files are written to a temporary name in the same directory, synced, validated, then renamed over the target. | R, T |
| ZT-06 | A step of `zethro-setup` has `check()` and `apply()` and a unit test for each against a fake root directory. | T |
| ZT-07 | Logs never contain a passphrase, key or token; a test greps the log of a full run for the test secrets. | T |

## 4. Package lists and preseed

| ID | Rule | Check |
|---|---|---|
| PL-01 | One package per line: `name[=version]  # rule-ID [R-ID ...]`, the rule of the package's group first (02-base PK-05, PK-10 to PK-19), then the requirements it serves; a line without a citation, or with a requirement first, fails lint. | L |
| PL-02 | The desktop list includes the server list by one `include server.list` line; nothing is listed twice. Packages of the server edition alone are in `server-only.list`, which the server edition installs with `server.list` and the desktop list never includes (06-network SS-06). The boot loader is in `uefi.list` and `bios.list`, which no edition list includes (02-base PK-05). | L |
| PL-03 | The preseed has one comment per line that names the question or the rule it presets; it validates with `debconf-set-selections --checkonly`. | V |

## 5. Commits and increments

As the kernel repository: tests before code; subject `area: summary` with areas `build`,
`conf`, `setup`, `doctor`, `update`, `theme`, `pkg`, `tests`, `site`, `docs`; body cites
requirement IDs; one increment per branch `dev/<increment>`.

## 6. Code style, binding for every own file

| ID | Rule | Check |
|---|---|---|
| CS-01 | Comments in the kernel manner: a header block per file stating purpose, the chapter rule it implements and its invariants; a doc comment per public function stating contract, failure modes and ownership of memory; inline comments explain why, never what the code already says. | R |
| CS-02 | Comments and identifiers are publicly agnostic: no person, machine name, path of a private host, date of a conversation, or reference to who wrote it. Only the repository, its documents and upstream references are cited. | L |
| CS-03 | OWASP secure coding on every line: allow-list validation of all external input, bounded buffers, no format strings from data, no shell interpretation, no secret in a log, every error handled or propagated, never swallowed. | R |
| CS-04 | Concise: a file is at most 400 lines and a function at most 60; one responsibility per file; no dead code, no speculative abstraction, no option nobody asked for. A longer file is split by responsibility, not by line count. | L |
| CS-05 | No boilerplate: no wrapper that forwards without adding a check, no getter for a public field, no comment that repeats the signature. | R |

## 7. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version |
| 2 | 2026-10-18 | CF-05: the column limit binds prose, code and line-oriented configuration; table rows, artwork, generated output and `.theme` files are exempt. PL-02: `server-only.list` for packages of the server edition alone. |
| 3 | 2026-10-18 | PL-02: `uefi.list` and `bios.list` for the boot loader of each firmware (02-base PK-05). |
| 4 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). ZT-04: exact host names. |
| 5 | 2026-10-18 | PL-01: the group's rule first (D02.1 task 4). |
| 6 | 2026-10-18 | Repository hygiene. The file is `docs/STANDARD.md` |
| 7 | 2026-10-18 | Owner answers to D02.2: CF-03 sort number by effect; CF-04 the `DSHELL` exception. |
| 8 | 2026-10-18 | LG-02: session fragments of `/etc/X11/Xsession.d` (D03.1 answers). |
| 9 | 2026-10-19 | LG-01: the `sha` feature for the build-machine tools `image`, `matrix` and `lint` (runner speed task). |
| 10 | 2026-10-23 | LG-02: the login environment `/etc/profile.d/zethro.sh` (D04.1 answers). |
| 11 | 2026-10-23 | LG-02: the preseed's early partitioning command, for question 4 of the installer (D06.1 decisions). |
| 12 | 2026-11-01 | LG-01: the shipped binaries on x86-64-v2; the build-machine tools stay on x86-64-v3 (decision of the project owner) |
| 13 | 2026-11-04 | CF-05: the `Choices` fields of a debconf template exempt from the column limit (D10.18) |
| 14 | 2026-11-05 | CF-04: the core limit line of `/etc/security/limits.conf` (decision of the project owner, D10.21) |
