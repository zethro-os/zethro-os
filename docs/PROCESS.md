# Process

Revision 9, 2026-11-04.

How an increment of Zethro OS is built and delivered, for the builder, whoever that is. The
repository is the only memory of the project: what is not written here, in the plan or in
the chapters does not bind.

## 1. Reading order

| Order | Document | Read |
|---|---|---|
| 1 | `docs/PROCESS.md` | All |
| 2 | `docs/execution_plan.md` | Section 1 (status), 2, 3, and the increment's entry in 4 |
| 3 | `docs/STANDARD.md` and `docs/STYLE.md` | All |
| 4 | `docs/spec/` | The chapters on the increment's **Read** line |
| 5 | `docs/REQUIREMENTS.md` | The requirements on the **Closes** line and the decisions they cite |

The increment to work on is the first row of the status table that is not `accepted`.

## 2. Rules

| # | Rule |
|---|---|
| 1 | One increment at a time. The builder does what its task list names and reports anything else as a deviation. |
| 2 | Tests and expectation files are committed before the code they test. |
| 3 | Own code is Zig 0.17.0; POSIX shell only where `docs/STANDARD.md` LG-02 allows; no Makefile; `zig build` is the only entry point. |
| 4 | No Debian package is modified. Zethro adds packages, files next to Debian's, and tools. |
| 5 | A setting, a package or a file enters the system only after its chapter names it, with the rule ID in a comment. |
| 6 | Requirements are not edited to fit the work; a requirement that cannot be met is reported with the reason. |
| 7 | Security checklist SC-01 to SC-13 on every line: allow-list validation, argument vectors, checksums before unpacking, atomic validated writes, no secrets in logs. |
| 8 | A security setting is never weakened to make a test pass; the test or the chapter is corrected, with the reason. |
| 9 | Plain ASCII in code, configuration and documents. |
| 10 | `main` moves only by merging an accepted increment. Nothing is pushed to a public remote without the project owner's instruction. |
| 11 | A test that cannot run on the builder's machine (no QEMU, no hardware) is reported as not run, never as passed. |
| 12 | The builder stops and reports, rather than trying again, when the same test has failed three times, when a security setting would have to be weakened, or when a requirement cannot be met as written. |
| 13 | Every increment ends with `evidence/<increment>.md`: the commands run, their output trimmed to the result lines, the matrix cells by identifier. No claim without its evidence line. |
| 14 | Each increment has a size from its scope: S small, M medium, L large. When the work outgrows its size, the builder reports to the project owner with what stands and what remains. The size is a working rule, reported to the project owner while the work runs, never in evidence files. |
| 15 | Every commit message ends with the trailer `Authored-By: Geo & team` and nothing else. No tool, model, assistant, budget, duration or effort figure appears in any committed file, commit message or pull request. A commit-msg hook enforces the trailer. The copyright holder's name in `NOTICE` and copyright lines is not a private person. |
| 16 | Smallest diff that meets the rule, no code the increment did not ask for, no abstraction with one caller, no option nobody set, no comment that restates the line. Every input validated before use, programs run by argument vector never a shell, paths absolute and no symbolic link followed on a write, least privilege by user, cgroup, filter and Landlock, no secret in a log, a ledger line or an error. Typed errors with names that read as reasons, one place maps them to exit codes. Files under four hundred lines, functions under sixty, lines under one hundred columns. A review finding of padding, duplication or an unvalidated input is fixed before push. The diff size in lines is in every report. |

## 3. Commands

| Command | Does |
|---|---|
| `zig build` | Tools and packages |
| `zig build check` | Lint, validation, unit tests, quick matrix |
| `zig build image -Dedition=server` | The installer image for one edition |
| `zig build matrix` | The full QEMU matrix |
| `zig build release` | Everything, signed; refuses on any failure |

## 4. Machines

| Name | Role |
|---|---|
| Build host A | A build host away from home. |
| Build host B | A build host at home. Also runs the nightly full matrix. |
| GitHub | Repository of record: organisation `zethro-os`, private until 1.0, `main` protected so that only the project owner merges; increments arrive as `dev/<increment>`. Lint and unit tests run in Actions on every push; the matrix runs on the hosts. The builder pushes `dev/<increment>` and opens a pull request; only the project owner merges. |
| Backup host | A machine at home that receives a nightly `git bundle` of every repository from the build host the owner worked on that day, plus the hosts' own local bundles. The repository of record is never the only copy. |
| Test host | Tests of the Zethro Core's runtime on a GPU when it has one; otherwise on the processor alone. |
| Test machines | Physical installs for the hardware checklist; never the repository's only copy of anything. |

### 4.1 Twins

Build hosts A and B are twins: the same installation, the same configuration, the same keys, the
same tool versions, kept identical by the same setup script. Work continues on whichever
one the owner is next to, from the last push. The first act on arrival is `git pull`; the
last act before leaving is `git push` of every branch, including unfinished ones. Nothing
exists on one host that is not on GitHub or in a bundle by the end of the day.

## 5. Identities

| Address | Use |
|---|---|
| `zethro.nest@gmail.com` | The public identity: commit author, GitHub organisation, licence contact, website |
| `george@zethro.pro` | The project owner's public address: it may appear in files, on public pages and in notices, such as `NOTICE` and the manual pages. The project owner's personal address never appears in a file, a commit or a page |

Commits are authored `Geo <zethro.nest@gmail.com>`; the trailer follows rule 15.

## 6. When blocked

| Situation | Do |
|---|---|
| A Debian fact (package name, version, file path) is uncertain | Verify it on a Debian 13 system or in the Debian package tracker; record it in the chapter with the mark V; never guess into a package list |
| The chapter and the plan disagree | Stop; report both texts |
| A hardening setting breaks a required function | Report; propose the relax instruction; do not drop the setting silently |
| The increment is larger than its size | Deliver the part that stands alone and passes; say what remains |

## 7. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version, with later changes up to rules 12 to 14 before D01.1 |
| 2 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). GitHub organisation, pull requests, mirror source |
| 3 | 2026-10-18 | Rule 15, commit trailer; commit author |
| 4 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). Rule 15 extended; rule 14 in working time; the party doing the work is the builder |
| 5 | 2026-10-18 | Written for a human reader, with the builder as the working party; history consolidated. |
| 6 | 2026-11-01 | The machines by role, without names, places or hardware; rule 14 sizes without hours; the internal address `george@zethro.pro` (decisions of the project owner, D10.9) |
| 7 | 2026-11-02 | Sec. 5: the public address may appear, the personal one never (decision of the project owner, D10.10) |
| 8 | 2026-11-04 | Rule 16, the code rules (decision of the project owner) |
| 9 | 2026-11-04 | Rule 15: the copyright holder's name is not a private person (decision of the project owner) |
