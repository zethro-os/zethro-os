# 05 Shell and developer tools

Specification chapter 5. Revision 5, 2026-10-18. Depends on: 01-overview, 02-base.

## 1. Shell

zsh with the Zethro configuration (D-04), the default shell of the administrator and of
every user created afterwards (the `DSHELL` line of `/etc/adduser.conf`, STANDARD CF-04).
bash stays for scripts and is the `/bin/sh` of Debian (dash) untouched.

| Part | Setting |
|---|---|
| Prompt | Starship, installed under `/opt/starship-<version>` with the `/opt/starship` link (L-04, 02-base sec. 3), with `conf/shell/starship.toml`: one line with user@host in accent, directory in cornflower, git branch and state in teal, language versions in amber when inside a project, time in rose (the five mark colours, in the mark's order); a second line for the input whose prompt character is the spiral glyph U+058E in accent, in the error colour after a failed command |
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
| SH-04 | A new shell opens in under 100 ms on the reference box (H) and in the 8-CPU matrix cell (T), measured on a user's second shell, since the first builds zsh's completion cache. |

## 2. Editors

| Editor | Where | Setting |
|---|---|---|
| nano | Both editions | Zethro `nanorc`: line numbers, syntax colours, soft wrap off, mouse on |
| micro | Both editions | Zethro colour scheme; `EDITOR` default on the server edition |
| Lite XL | Desktop edition | Installed from upstream (02-base sec. 3) under `/opt/lite-xl`, desktop entry, Zethro colour scheme and the JetBrains Mono font; `EDITOR` default on the desktop edition for terminals, `xdg-open` default for text files |
| Mousepad | Desktop edition | Quick edits from the file manager |

## 3. Developer set

| Tool | Version source | Check in `zethro-doctor` |
|---|---|---|
| GCC, g++, make, gdb, pkg-config, cmake, ninja | Debian (GCC 14.2) | `gcc --version` and the C example builds |
| Python 3.13, pip, venv | Debian | `python3 -c 'import sys'` and the Python example runs; `pip` installs only into virtual environments (`PIP_REQUIRE_VIRTUALENV=true` set for all users in `/etc/profile.d/zethro.sh`) |
| Zig 0.17.0 | Upstream archive, pinned | `zig version` equals the pin and the Zig example builds |
| git | Debian | `git --version`; a Zethro `gitconfig` template with sensible defaults (`init.defaultBranch main`, `pull.rebase true`, colours) |
| Midnight Commander | Debian | Starts; the Zethro skin |
| htop, tmux, tree, jq, ripgrep, fd, bat, strace, lsof | Debian | Present |

| # | Rule |
|---|---|
| DV-01 | `/usr/share/zethro/examples` holds `hello.c`, `hello.py`, `hello.zig` and a `Makefile`, each with a comment that explains how it is built; `zethro-doctor` builds and runs all three (R-TOOL-04). |
| DV-02 | No language runtime beyond Python and the C library is preinstalled; Node, Java, Go and Rust are one apt line each, listed in the user guide. |
| DV-03 | Manual pages are installed for everything listed; `man` and `--help` are verified by the doctor (R-TOOL-05). |

## 4. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version |
| 2 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). |
| 3 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). fd alias, pip variable, Starship location |
| 4 | 2026-10-18 | SH-01: the loader `/etc/zsh/zethro.zsh` (D02.2) |
| 5 | 2026-10-18 | Owner answers to D02.2: SH-04 on the second shell; `DSHELL` edited in place (STANDARD CF-04) |
