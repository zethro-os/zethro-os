# Evidence: the 1.0 sweep

Branch `dev/sweep-1.0`, from `main` at `91c73c6`. Commands run on the build machine on
2026-11-01 (UTC). The whole tree at `91c73c6` and the whole history, 420 commits of every
branch (`git log --all`), searched for three groups of words that must not appear in public:

| Group | What was searched |
|---|---|
| A | Names of models and of the tools that helped write the repository, and their files |
| B | Names of the project's private machines, and the home directory of the build user |
| C | Budget and hour figures of the work: sizes in hours or days, working time, budgets |

This file names no word of the three groups itself: each hit is given by its commit, file
and line, so the file is not a hit of its own. Nothing was rewritten; the decisions are the
project owner's.

Commands, the patterns elided:

```
$ git grep -nIiE '<pattern>'                                    # the tree
$ git log --all -i -G'<pattern>' --format='C %h %ad %s' --name-only   # the history
$ git log --all -i --grep='<pattern>' --format='%h %s'          # the commit messages
```

## 1. Summary

| Group | Commit messages | Tree at `91c73c6` | History only (removed since) |
|---|---|---|---|
| A | None | None | 1 hit, 1 file |
| B | None | 6 lines in 4 files | None |
| C | None | 6 lines in 3 files, plus the overnight log | 1 line in 1 file |

`1f13129` (2026-10-18, "Zethro OS at increment D02.1") is the first commit of the
history: every file it holds is in the history from it on, so each tree hit below that
dates from the first documents is in `1f13129` too.

## 2. Group A: models and tools

| Commit | Date | File | Line | Hit |
|---|---|---|---|---|
| `e4c3ce9` | 2026-10-23 | `evidence/D06.1.md` | DD-02 row, added | The path of the helping tool's local settings file in the working tree |
| `c6f646c` | 2026-10-23 | `evidence/D06.1.md` | DD-02 row, removed | The same line removed; absent from the tree since |

False positives, not hits: `1f13129` matches only `LLMNR` (`conf/resolved.conf`,
`docs/spec/06-network.md`, `evidence/D02.1.md`, `tools/setup/steps/network.zig`), the
name of a resolver protocol.

## 3. Group B: private machines

Every hit is in the tree today and has been there since `1f13129`, except the last.

| File | Line | Hit | Since |
|---|---|---|---|
| `docs/PROCESS.md` | 55 | The row of the build host abroad: its name, city, make and model, processor, memory | `1f13129` |
| `docs/PROCESS.md` | 56 | The row of the build host at home: its name, city, make and model, processor, memory | `1f13129` |
| `docs/PROCESS.md` | 58 | The row of the backup machine and its nightly bundle, naming both build hosts | `1f13129` |
| `docs/PROCESS.md` | 59 | The row of the machine for local model serving tests (also group A in its wording) | `1f13129` |
| `docs/PROCESS.md` | 64 | "... are twins": both build hosts by name | `1f13129` |
| `docs/REQUIREMENTS.md` | 63 | D-12: both build hosts by name | `1f13129` |
| `docs/spec/01-overview.md` | 61-63 | The reference box "of the ... class" and the build machine, by name | `1f13129` |
| `evidence/D10.4.md` | 126 | The build user's home directory, the container's network and id map | `b341239` |

Not hits: `Mirror` in `conf/base.zon:12,16`, `conf/preseed/zethro.cfg:19`,
`docs/spec/02-base.md:13,144`, `docs/spec/03-installer.md:62`, `evidence/D01.2.md:251`,
`evidence/D07.1.md:17`, `evidence/docs-review-1.md:66`, `tools/point.zig:302,308` is the
Debian package mirror; `evidence/D10.3.md:187,258` name the backup machine only by its
role in `docs/PROCESS.md` sec. 4. The paths under `/store/zethro/` (`docs/RELEASING.md`,
`docs/guides/admin.md`, `conf/host/zethro-matrix.service`) and the account names of the
signing rehearsal are the documented layout of a build host, not a machine's name; the
`192.168.1.x` addresses of `docs/guides/admin.md` are examples.

## 4. Group C: budgets and hours of the work

In the tree at `91c73c6`:

| File | Line | Hit | Since |
|---|---|---|---|
| `docs/PROCESS.md` | 38 | Rule 14: the budget of each size in hours and days of working time | `1f13129` |
| `docs/PROCESS.md` | 95 | Revision 4: "rule 14 in working time" | `1f13129` |
| `docs/execution_plan.md` | 48 | The sizes in hours and days of working time | `1f13129` |
| `docs/execution_plan.md` | 593 | Revision 10: "Sizes in working time" | `1f13129` |
| `evidence/docs-review-2.md` | 102 | Finding 31: rules 14 and 15 | `1f13129` |
| `evidence/docs-review-2.md` | 103 | Finding 32: run times removed from two evidence files before the first commit | `1f13129` |
| `evidence/overnight.md` | 3 | "One line every two hours" while the builder works alone | `5d39850` |
| `evidence/overnight.md` | 5 on | 22 lines, each the time of day of an overnight report | `5d39850` on |

Only in the history, removed since:

| Commit | Date | File | Hit |
|---|---|---|---|
| `c980bb1`, `36e52d5` | 2026-10-23, 2026-10-29 | `docs/spec/09-testing.md` | "36 cells, 3 hours on the build machine", a figure of the matrix, since replaced |

Figures of the product, not of the work, and not hits: `docs/PROCESS.md:39` (rule 15,
which forbids the figures), the performance budgets of `docs/spec/01-overview.md` sec. 4
and `docs/spec/04-desktop.md` sec. 4, R-PIPE-03's three hours of the pipeline
(`docs/REQUIREMENTS.md:159`, `docs/execution_plan.md:437`, `evidence/D10.4.md:96`), the
fail2ban ban of one hour (`docs/spec/06-network.md:56`, `evidence/D05.1.md`), the build's
memory budget (`evidence/D10.4.md:180`), and the design tokens of `theme/`.

## 5. What a decision would cover

| # | Hits | Choices |
|---|---|---|
| 1 | Group B in `docs/PROCESS.md`, `docs/REQUIREMENTS.md`, `docs/spec/01-overview.md` | Replace the names by roles (build host A, B, the backup machine) in a revision, or keep them |
| 2 | Group C in `docs/PROCESS.md` rule 14 and the plan's sizes | Keep the sizes without their hours, or keep them |
| 3 | `evidence/D10.4.md:126` | Replace the home directory by "the build user's home" |
| 4 | Every hit in the history (`1f13129` holds groups B and C; `e4c3ce9` group A) | A new tree changes none of them: only a rewritten history or a new public repository started from a clean tree removes them |
