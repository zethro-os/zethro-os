# Evidence hygiene-1 Repository hygiene

Branch `dev/hygiene-1`, created from `main` after the merge of PR #5 (`48628c1`). Size S:
documents, one workflow file, `.gitignore`. Date 2026-10-18.

## 1. Commands

```
$ git mv -v docs/HACKING.md docs/STANDARD.md
Renaming docs/HACKING.md to docs/STANDARD.md
$ git rm AGENTS.md
rm 'AGENTS.md'
$ printf 'Read docs/PROCESS.md and follow it.\nReport the first unaccepted increment of
  docs/execution_plan.md.\n' > AGENTS.md
$ git status --short --ignored AGENTS.md
D  AGENTS.md
!! AGENTS.md
$ git check-ignore -v AGENTS.md
.gitignore:7:/AGENTS.md	AGENTS.md
$ git status --short          (after git add -A, the two files)
R  AGENTS.md -> docs/PROCESS.md
R  docs/HACKING.md -> docs/STANDARD.md
```

Git records the content of the removed `AGENTS.md` and the new `docs/PROCESS.md` as a
rename, by similarity. The untracked `AGENTS.md` on the build host holds the two lines of
the brief and is ignored (`!!`).

## 2. Citations

`grep -rc` over the working tree, `.git`, `.zig-cache` and `zig-out` excluded; files with
no match omitted.

Before:

```
HACKING: 30 files, 40 lines
AGENTS.md:2 build.zig:2 build.zig.zon:1 conf/packages/bios.list:1
conf/packages/server-only.list:1 conf/packages/uefi.list:1 conf/preseed/late.sh:1
conf/preseed/zethro.cfg:1 CONTRIBUTING.md:1 docs/brief/zethro-os-brief.html:2
docs/BUILD.md:2 docs/execution_plan.md:1 docs/spec/01-overview.md:1 docs/spec/02-base.md:1
docs/spec/03-installer.md:1 docs/STYLE.md:2 evidence/D01.1.md:2 evidence/D01.2.md:1
evidence/D02.1.md:1 evidence/docs-review-1.md:2 .github/workflows/check.yml:1 README.md:1
tools/args.zig:1 tools/base.zig:1 tools/lint.zig:3 tools/matrix.zig:1 tools/pkglist.zig:2
tools/qemu.zig:1 tools/setup/fake.zig:1 tools/setup/step.zig:1
AGENTS: 17 files, 37 lines
AGENTS.md:1 build.zig:1 docs/brief/zethro-os-brief.html:2 docs/execution_plan.md:2
docs/REQUIREMENTS.md:2 docs/spec/01-overview.md:2 docs/STYLE.md:1 evidence/D01.1.md:4
evidence/D01.2.md:2 evidence/D02.1.md:4 evidence/docs-review-1.md:4
evidence/docs-review-2.md:5 .github/workflows/check.yml:1 README.md:1
tests/matrix/README.md:1 tools/lint_repo.zig:1 tools/lint.zig:3
```

After, before this file was written:

```
HACKING: 0
AGENTS:
.gitignore:2
docs/PROCESS.md:1
```

`docs/PROCESS.md`: its own history row (rev 5). `.gitignore`: the comment and the entry of
item 3, which must name the file. This file names both words by necessity.

Rules: `docs/HACKING.md` became `docs/STANDARD.md`, `HACKING` as a document name became
`STANDARD` (rule IDs such as `STANDARD ZT-04`), `AGENTS.md` became `docs/PROCESS.md`, and
`AGENTS` as a document name `PROCESS`. The lint reads rule IDs from every `docs/*.md`, so
it reads `docs/STANDARD.md` and `docs/PROCESS.md` without a path in its code; its test of
file kinds names `docs/STANDARD.md`.

## 3. Checks

```
$ zig build lint
lint: 511 files, 0 findings
$ zig build test --summary all
Build Summary: 11/11 steps succeeded; 177/177 tests passed
```

The workflow was not parsed or run on the build host (no YAML parser installed; Actions
runs it on the push of this branch).

## 4. Delivery note

### 4.1 Result

The standard is `docs/STANDARD.md`, titled "Zethro OS Standard"; the process is
`docs/PROCESS.md`, for a human reader, with the builder as the working party and the rule
numbers, Machines, Identities and twins sections of the old file; the root `AGENTS.md` is
gone from the repository and ignored; the workflow runs lint and unit tests as two parallel
jobs with the Zig tarball and Zig's global cache kept by `actions/cache`, keyed on the Zig
checksum. Pushed as `dev/hygiene-1`, not merged.

### 4.2 Files

`docs/STANDARD.md` (renamed, rev 6), `docs/PROCESS.md` (new, rev 5), `AGENTS.md` (removed),
`.gitignore`, `.github/workflows/check.yml`, `README.md`, `CONTRIBUTING.md`,
`docs/REQUIREMENTS.md` (rev 8), `docs/execution_plan.md` (rev 11), `docs/STYLE.md` (rev 6),
`docs/BUILD.md` (rev 4), `docs/spec/01-overview.md` (rev 4), `02-base.md` (rev 7),
`03-installer.md` (rev 9), `docs/brief/zethro-os-brief.html`, `tests/matrix/README.md`, the
evidence of D01.1, D01.2, D02.1 and review rounds 1 and 2, comments in `build.zig`,
`build.zig.zon`, `conf/packages/bios.list`, `server-only.list`, `uefi.list`,
`conf/preseed/late.sh`, `zethro.cfg`, `tools/args.zig`, `base.zig`, `lint.zig`,
`lint_repo.zig`, `matrix.zig`, `pkglist.zig`, `qemu.zig`, `setup/fake.zig`, `setup/step.zig`,
and this file.

### 4.3 Explanation

The citations were replaced by one pass over the tracked text files with the rules of
sec. 2, then read back: two comment lines grew but stay within the column limit, and the
column layout of the brief's file tree was restored by hand, with `PROCESS.md` under
`docs/`. In the workflow the tarball is still checked against its SHA-256 before it is
unpacked, also when it comes from the cache (SC-07). `actions/cache` is pinned by the commit
of its release v6.1.0 (`55cc834`), as `actions/checkout` is.

### 4.4 Deviations

| # | Deviation | Authority |
|---|---|---|
| 1 | No workflow run time before or after | Rule 15 of `docs/PROCESS.md` allows no duration figure in a committed file; the project owner decides |
| 2 | Rule 14 says the budget is reported to the project owner while the work runs, where the old file said "in the session" | Written for a human reader (item 2) |
| 3 | The brief's text: the working party is the builder in its file tree and in "How work runs"; the Core's agents stay | Item 2 and round 2 |
| 4 | `docs/brief/zethro-os-brief.html` is generated output, edited in place | No generator in the repository |
| 5 | The Zig global cache has one key per job, `zig-global-lint-...` and `zig-global-test-...`, both on the checksum | The two jobs compile different roots; a shared key, saved once, would keep only the first job's cache |

### 4.5 Requirements

No state changed.
