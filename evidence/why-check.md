# why-check: every Zethro-written file answers `zethro why`

The matrix runner asks `zethro why` (05-shell-tools ZW-01) for each file Zethro wrote on one
server cell and one desktop cell, and fails the cell on a file that does not answer.

## 1. The check

`ssh why`, a fixed command in `tools/remote.zig`, run as the test user, no `sudo`:

| Set of files | Taken from |
|---|---|
| The files of every package `zethro-*` | `dpkg -L` of each, regular files only |
| The files stage 2 wrote | `grep -rIls 'Managed by zethro-setup; rule' /etc /usr/local`, plus `/etc/issue` and `/etc/motd.d/zethro`, which ZW-01 shows as they are |

Each file goes to `zethro why`; one that exits non-zero is printed as `why: unanswered
<path>`, and the command ends with `why: <n> files, <m> unanswered` and the exit status of
`m = 0`. The cells expect `files, 0 unanswered` and forbid `why: unanswered`
(`tests/matrix/parts/why.part`, included by `uefi-server-2g-encrypted-dhcp-fresh` and
`bios-desktop-8g-plain-static-fresh`).

## 2. The count

| Cell | Files asked | Unanswered |
|---|---|---|
| `uefi-server-2g-encrypted-dhcp-fresh` (server) | 83 | 0 |
| `bios-desktop-8g-plain-static-fresh` (desktop) | 319 | 0 |

## 3. Builder decisions, owner to confirm

| # | Decision | Reason |
|---|---|---|
| 1 | The two quick-matrix cells carry the check | They run on every `zig build check`; the full matrix's fresh cells share their images |
| 2 | A file the test user cannot read is not asked: a managed file under a mode that hides it (for example under `/etc/sudoers.d`) is not found by `grep -s` and is not in the count | The test sudoers entry names three commands and the brief asks for no new one; the files of the packages are all asked, `dpkg -L` needing no read |
| 3 | `/usr/share/doc/zethro` and the manual pages are in the count | They are files of `zethro-*` packages; `zethro why` answers `no header` for them, which is an answer (ZW-01) |

## 4. Commands

| Command | Result |
|---|---|
| `zig build test` | all passed, the unit test of the fixed command's parts |
| `zig build lint` | 0 findings in the tree; the one finding is a local file not tracked |
| `zig build check -Dcache=/store/zethro/cache`, fresh clone of the same code | exit 0; the two cells above ok |
