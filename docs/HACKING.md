# Zethro OS Standard

Revision 1, 2026-10-15. Applies to every own file: Zig tools, shell glue, configuration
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
| LG-01 | Zig 0.17.0 exactly, installed under `/opt/zig` by checksum, for every tool. Binaries target x86-64-v3 (`-Dcpu=x86_64_v3`). Dependencies outside the Zig standard library are only Debian 13 C libraries, linked dynamically, each named in the chapter that uses it with the package and the reason; no vendored C, no patched C, no C source in this repository beyond what `@cImport` translates. | L |
| LG-02 | POSIX shell (`#!/bin/sh`, dash-compatible) only where Debian expects a script: the preseed `late` command, `DEBIAN/postinst`, systemd `ExecStart` lines. Each such script is under 50 lines, calls a Zig tool for anything beyond moving files, and passes `shellcheck` with no warnings. | L |
| LG-03 | Python only in `site/` for generation if Zig is impractical there; never on the installed system's path as a Zethro dependency. | R |
| LG-04 | No other language. No Makefile. `zig build` is the only entry point. A Zig version change or a new C library is its own increment with the matrix green before and after. | L |

## 2. Configuration files

| ID | Rule | Check |
|---|---|---|
| CF-01 | Every file `zethro-setup` writes starts with the managed-file header (03-installer ST-03) and cites the chapter rule for each setting in a comment. | L |
| CF-02 | Every file is validated by its consumer before it takes effect; a file with no validator gets a unit test that parses it. | V |
| CF-03 | One setting, one file, under the `.d` directory of its subsystem, so one can be relaxed alone; sort order `50-zethro-*`, local overrides `90-local-*`. | R |
| CF-04 | Nothing is edited in place in a Debian-owned file; Zethro adds files next to it. | L |
| CF-05 | ASCII, LF line endings, no trailing spaces, 100 columns. | L |

## 3. Zig tools

The kernel standard's rules for layout, naming, errors, comments and tests apply (ZG, ER,
CM, TE sections), with these changes:

| ID | Rule | Check |
|---|---|---|
| ZT-01 | The standard library is used freely; the kernel's `lib` restriction does not apply. | - |
| ZT-02 | A tool takes an explicit allocator at `main` and passes it down; no global allocator. | R |
| ZT-03 | Processes are started with argument vectors through `std.process`; never a shell string. | L |
| ZT-04 | Every path, package name, URL, version and checksum from a configuration file or the network is validated by allow-list before use: package names `[a-z0-9][a-z0-9+.-]*`, versions by the Debian version grammar, URLs `https://` only from the hosts in `conf/upstream.zon`. | T |
| ZT-05 | Files are written to a temporary name in the same directory, synced, validated, then renamed over the target. | R, T |
| ZT-06 | A step of `zethro-setup` has `check()` and `apply()` and a unit test for each against a fake root directory. | T |
| ZT-07 | Logs never contain a passphrase, key or token; a test greps the log of a full run for the test secrets. | T |

## 4. Package lists and preseed

| ID | Rule | Check |
|---|---|---|
| PL-01 | One package per line: `name[=version]  # R-ID or rule-ID`; a line without a citation fails lint. | L |
| PL-02 | The desktop list includes the server list by one `include server.list` line; nothing is listed twice. | L |
| PL-03 | The preseed has one comment per line that names the question or the rule it presets; it validates with `debconf-set-selections --checkonly`. | V |

## 5. Commits and increments

As the kernel repository: tests before code; subject `area: summary` with areas `build`,
`conf`, `setup`, `doctor`, `update`, `theme`, `pkg`, `tests`, `site`, `docs`; body cites
requirement IDs; one increment per branch `dev/<increment>`.
