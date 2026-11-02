# 05 Shell and developer tools

Specification chapter 5. Revision 17, 2026-11-02. Depends on: 01-overview, 02-base.

## 1. Shell

zsh with the Zethro configuration (D-04), the default shell of the administrator and of
every user created afterwards (the `DSHELL` line of `/etc/adduser.conf`, Zethro's own
file in place of Debian's, which is diverted, 03-installer ST-18; STANDARD CF-04).
bash stays for scripts and is the `/bin/sh` of Debian (dash) untouched.

| Part | Setting |
|---|---|
| Prompt | Starship, installed under `/opt/starship-<version>` with the `/opt/starship` link (L-04, 02-base sec. 3), with `conf/shell/starship.toml`: one line, user@host in accent, the directory in cornflower, inside a git repository the branch and its state in teal, `*` changed, `+` staged, `?` untracked, `!` conflicts, `+n` and `-n` ahead and behind (decision of the project owner, D10.7), then the prompt character U+276F HEAVY RIGHT-POINTING ANGLE QUOTATION MARK ORNAMENT, written `\u276F` in the file, in accent, rose after a failed command; the time, in rose, in the right prompt alone; no blank line between prompts; no other character outside ASCII, so no symbol font is needed (decision of the project owner, D10.5). A personal prompt, such as one with images, is the user's own `~/.config/starship.toml`, not the product's |
| Highlighting | `zsh-syntax-highlighting`: commands green when they exist, red when they do not; paths underlined |
| Suggestions | `zsh-autosuggestions` from history, accepted with the right arrow |
| History | 100,000 lines, shared between terminals, timestamps, duplicates dropped, `Ctrl+R` through fzf |
| Completion | zsh's own, menu style, case insensitive, with descriptions |
| Keys | Emacs bindings; `Ctrl+Left` and `Ctrl+Right` by word; `Home` and `End` |
| Aliases | `ll`, `la`, `..`, `...`, `g` for git, `cat` kept as cat (bat is `b`), `alias fd=fdfind` (Debian installs fd-find as `fdfind`) |
| Colours | The Zethro terminal scheme; `LS_COLORS` from the theme; `less` with colours |

| # | Rule |
|---|---|
| SH-01 | The configuration lives in `/etc/zsh/zshrc.d/zethro-*.zsh` and is loaded by `/etc/zsh/zethro.zsh`; a user's `~/.zshrc` from `/etc/skel` holds one line that sources it and a comment that says where to put personal settings. V, D02.2: Debian's `/etc/zsh/zshrc` loads no `zshrc.d`, and it is not edited (STANDARD CF-04). |
| SH-02 | Every alias and function is a single line with a comment; nothing shadows a standard command with different semantics. |
| SH-03 | Non-interactive shells load nothing of this (scripts stay fast and predictable). |
| SH-04 | A new shell opens in under 100 ms on the reference box (H) and in the 4-CPU matrix cells (T), both quick cells among them (09-testing MX-07; decision of the project owner, D06.2), measured on a user's second shell, since the first builds zsh's completion cache. |

## 2. Editors

| Editor | Where | Setting |
|---|---|---|
| nano | Both editions | Zethro `nanorc`: line numbers, syntax colours, soft wrap off, mouse on |
| micro | Both editions | Zethro colour scheme; `EDITOR` default on the server edition |
| Lite XL | Desktop edition | Installed from upstream (02-base sec. 3) under `/opt/lite-xl`, desktop entry, Zethro colour scheme and the JetBrains Mono font; `EDITOR` default on the desktop edition for terminals, `xdg-open` default for text files |
| Mousepad | Desktop edition | Quick edits from the file manager |

| # | Rule |
|---|---|
| ED-01 | nano: `/etc/skel/.nanorc` sets line numbers and the mouse and leaves soft wrap off. nano reads the user's `~/.nanorc` after `/etc/nanorc` (V, `nano(1)` 8.4); Debian's `/etc/nanorc` already includes the syntax files `/usr/share/nano/*.nanorc` (V, nano 8.4-1), whose colours are the terminal's, so the syntax colours follow LK-02 of 04-desktop without a file of their own. |
| ED-02 | micro: `/etc/skel/.config/micro/settings.json` selects the colour scheme `zethro`, `/etc/skel/.config/micro/colorschemes/zethro.micro`, which names only the 16 terminal colours, so it follows LK-02. micro reads only the user's `~/.config/micro` (V, upstream `runtime/help/colors.md`); its settings file is JSON5 and takes the header as a `//` comment (V, `internal/config/settings.go` of 2.0.14, the version of Debian 13). |
| ED-03 | Lite XL: the scheme `data/colors/zethro.lua` takes the colours of `theme/design.zon` (dark) and `theme/terminal.zon`; the plugin `data/plugins/zethro.lua` selects it for every user (02-base UP-06). The code font is JetBrains Mono already: Lite XL ships it in `data/fonts/` and loads it by default (V, `data/core/style.lua` of 2.1.8). |
| ED-04 | `/etc/profile.d/zethro.sh` sets `EDITOR` (micro on the server edition, `lite-xl` on the desktop) and `PIP_REQUIRE_VIRTUALENV=true`. Debian's zsh reads no `/etc/profile` (V, `/etc/zsh/zprofile` of zsh-common 5.9-8 holds comments only), so `zethro-10-shell.zsh` sources the file for interactive zsh. From D10.12 it also puts `/usr/sbin` and `/sbin` at the end of `PATH` once, on both editions, so `swapon`, `ip` and the like run by name as a user, as a user can run them to read (E, the test host: `swapon` not found as a user; decision of the project owner, D10.12 item 9). |

## 3. Developer set

| Tool | Version source | Check in `zethro-doctor` |
|---|---|---|
| GCC, g++, make, gdb, pkg-config, cmake, ninja | Debian (GCC 14.2) | `gcc --version` and the C example builds |
| Python 3.13, pip, venv | Debian | `python3 -c 'import sys'` and the Python example runs; `pip` installs only into virtual environments (`PIP_REQUIRE_VIRTUALENV=true` set for all users in `/etc/profile.d/zethro.sh`) |
| Zig 0.17.0 | Upstream archive, pinned | `zig version` equals the pin and the Zig example builds |
| git | Debian | `git --version`; a Zethro `gitconfig` template with sensible defaults (`init.defaultBranch main`, `pull.rebase true`, colours) |
| Midnight Commander | Debian | Starts; the Zethro skin (DV-05) |
| htop, tmux, tree, jq, ripgrep, fd, bat, strace, lsof | Debian | Present |

| # | Rule |
|---|---|
| DV-01 | `/usr/share/zethro/examples` holds `hello.c`, `hello.py`, `hello.zig` and a `Makefile`, each with a comment that explains how it is built; `zethro-doctor --full` builds and runs all three (R-TOOL-04; without `--full` the check is skipped, D10.12) in a private temporary directory under `/var/tmp`, as `/tmp` is `noexec` (07 sec. 4), which it removes afterwards (07-security sec. 5). The package `zethro-examples` installs them (PK-16). |
| DV-02 | No language runtime beyond Python and the C library is preinstalled; Node, Java, Go and Rust are one apt line each, listed in the user guide. |
| DV-03 | Manual pages are installed for everything listed; `man` and `--help` are verified by the doctor (R-TOOL-05). The upstream extras ship no manual page (V, D04.1: none in the Zig, Lite XL or Starship archive); for them the doctor verifies the version option alone: `zig version`, `starship --version`. Lite XL, a graphical editor, has neither: any option opens the editor (V, 2.1.8), so R-TOOL-05, which binds command-line tools, does not reach it. The manual pages of GCC and GDB come from `gcc-doc` and `gdb-doc` (02-base PK-15 (5)). | From D10.7 (decision of the project owner) each Zethro command has its manual page, in the package that ships it: `zethro(1)` and `zethro-doctor(1)` in `zethro-doctor`, `zethro-setup(8)`, `zethro-update(8)`; each answers `--help` with its usage, exit 0, as any user; the doctor checks the four with Debian's commands. `zethro-verify(1)` of `zethro-keyring` is the one command without `--help`: an option it does not know prints its usage, exit 4 (08-pipeline RP-10; D10.13, builder decision, owner to confirm). The commands that need root, `zethro-doctor` without arguments, `zethro-setup` and `zethro-update`, say so when run without it, `<command>: run it as root: sudo <command>`, exit 3 (decision of the project owner, D10.7). From D10.8 (decision of the project owner) each page ends, in the GNU form, with `AUTHOR`, `Written by George Vasilache <george@zethro.pro>.`, then `COPYRIGHT`, `Copyright 2026 George Vasilache. Apache License 2.0.`; the lint checks the two sections and their order.
| DV-04 | `/etc/gitconfig`, the system file of git, holds `init.defaultBranch main`, `pull.rebase true` and `color.ui auto`; the git package ships no `/etc/gitconfig` (V, git 2.47.2-0.2), so the file is Zethro's, not an edit. |
| DV-05 | Midnight Commander's skin is `/etc/mc/skins/default.ini`, which mc reads when neither an option, `MC_SKIN` nor the user's configuration names one (V, `mc(1)` 4.8.33); the mc packages ship no `/etc/mc/skins/` (V, mc and mc-data 4.8.33-1). It names the 16 terminal colours only, so it follows LK-02; its frames are `+`, `-` and `|`, since mc's own skins draw them with non-ASCII characters (STANDARD CF-05). |
| DV-06 | `/usr/share/doc/zethro` holds the documents of the release's tag as they are in the repository: the specification, `docs/spec/*.md`, in `spec/`, and the guides, `docs/guides/*.md`, in `guides/`, from the package `zethro-doc`, architecture all, on both editions (02-base PK-16; decision of the project owner, D10.9). |

## 4. The system names itself

`zethro why <argument>` answers where a line of the system comes from (decision of the
project owner, D10.6). The command is `/usr/bin/zethro`, a link to `/usr/bin/zethro-doctor`,
which answers as `zethro` when called by that name (builder decision, D10.6); its code is
`tools/why.zig`, in the package `zethro-doctor`. Both commands are in `/usr/bin`, on every
user's path (decision of the project owner, D10.7).

| # | Rule |
|---|---|
| ZW-01 | A path, absolute: a file whose first line carries the header of 03-installer ST-03, or one of the files shown as they are, `/etc/issue` and `/etc/motd.d/zethro` (ST-18), answers `written by zethro-setup <version>, rule <ID>`; a file of a package `zethro-*` (`dpkg-query -S`) answers its citation, the first comment line after its SPDX line, or `no header` for a file without one, such as a binary or an image; either then names the package, its version and the increments of that version, the first entry of `/usr/share/doc/<package>/changelog` (08-pipeline RP-08). A path of another package answers `not a Zethro line: <package>`; a path no package owns, `not a Zethro line: no package owns it`. |
| ZW-02 | A package name: its line in the package lists of `conf/packages/`, compiled into the command, answers `<package>: <the line's comment> (<list>)`; a `zethro-*` package its version and increments; any other, `not a Zethro line: <package> is Debian's`. |
| ZW-03 | A port number, 1 to 65535: each line of Zethro's ruleset, `/etc/nftables.d/zethro.nft` (07-security sec. 2), whose `dport` names the port and accepts, with the nearest comment line above it; a line of the administrator's files `/etc/zethro/local/nftables*.conf` (FW-01) is named as theirs; no line answers `not a Zethro line: port <n> is not opened`. |
| ZW-04 | Anything else answers `not a Zethro line: <argument>`. An argument is checked against an allow-list before it is used (SC-01); the command reads, and changes nothing; exit status 0 for a Zethro answer, 1 for `not a Zethro line`, 2 for a usage error. |
| ZW-05 | `fastfetch` (02-base PK-21) reads `/etc/xdg/fastfetch/config.jsonc`, written by the step `shell` from `conf/fastfetch/config.json`, which carries the Zethro mark as plain ASCII, shown beside the system's name and release, and fastfetch's own module list otherwise. |
| ZW-06 | A Zethro answer of ZW-01 ends with the line `  chapter /usr/share/doc/zethro/spec/<chapter>.md` (DV-06) when the chapter is installed: for a managed file, the chapter in which a table line begins with `\| <ID> \|` of its rule; for a packaged file, the chapter whose number begins its citation (`03-installer ST-08: ...`, `06 NP-01: ...`). No chapter found, no line (decision of the project owner, D10.9). |

## 5. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version |
| 2 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). |
| 3 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). fd alias, pip variable, Starship location |
| 4 | 2026-10-18 | SH-01: the loader `/etc/zsh/zethro.zsh` (D02.2) |
| 5 | 2026-10-18 | Owner answers to D02.2: SH-04 on the second shell; `DSHELL` edited in place (STANDARD CF-04) |
| 6 | 2026-10-23 | ED-01 to ED-04; DV-01 temporary directory; DV-03 upstream extras; DV-04, DV-05 (D04.1) |
| 7 | 2026-10-23 | ED-03 the font Lite XL ships; DV-03 Lite XL, GCC and GDB manual pages; DV-05 ASCII frames (D04.1) |
| 8 | 2026-10-23 | DV-03 after R-TOOL-05 revision 17 and PK-15 (5) (D04.1 answers) |
| 9 | 2026-10-23 | DV-01 the examples under `/var/tmp` (D05.1) |
| 10 | 2026-10-24 | SH-04 measured in the 4-CPU cells, both quick cells (D06.2 decisions) |
| 11 | 2026-10-30 | Prompt: one line, user@host, directory and the prompt character U+276F; the time in the right prompt (D10.5, decision of the project owner) |
| 12 | 2026-10-31 | Sec. 4: `zethro why`, ZW-01 to ZW-05, and fastfetch; `DSHELL` in Zethro's own `adduser.conf` (D10.6, decisions of the project owner) |
| 13 | 2026-10-31 | Prompt: the git branch and state again; ZW: both commands in `/usr/bin`; DV-03: a manual page and `--help` for each Zethro command, the root-only commands say so (D10.7, decisions of the project owner) |
| 14 | 2026-10-31 | DV-03: the manual pages end with AUTHOR and COPYRIGHT (D10.8, decision of the project owner) |
| 15 | 2026-11-01 | DV-06: the documents in `/usr/share/doc/zethro`; ZW-06: `zethro why` names the installed chapter (D10.9, decisions of the project owner) |
| 17 | 2026-11-02 | ED-04: `/usr/sbin` and `/sbin` in the user's `PATH` (D10.12 item 9, decision of the project owner) |
| 16 | 2026-11-02 | DV-01: the examples built by `zethro-doctor --full` alone (D10.12 item 8, decision of the project owner) |
| 18 | 2026-11-02 | DV-03: `zethro-verify(1)` and its usage (D10.13) |
