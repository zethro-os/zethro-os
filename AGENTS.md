# Working instructions

For whoever implements an increment of Zethro OS, person or automated agent. The repository
is the only memory of the project.

## 1. Reading order

| Order | Document | Read |
|---|---|---|
| 1 | `AGENTS.md` | All |
| 2 | `docs/execution_plan.md` | Section 1 (status), 2, 3, and the increment's entry in 4 |
| 3 | `docs/HACKING.md` | All |
| 4 | `docs/spec/` | The chapters on the increment's **Read** line |
| 5 | `docs/REQUIREMENTS.md` | The requirements on the **Closes** line and the decisions they cite |

The increment to work on is the first row of the status table that is not `accepted`.

## 2. Rules

| # | Rule |
|---|---|
| 1 | One increment at a time. Do what its task list names; report anything else as a deviation. |
| 2 | Tests and expectation files are committed before the code they test. |
| 3 | Own code is Zig 0.17.0; POSIX shell only where `docs/HACKING.md` LG-02 allows; no Makefile; `zig build` is the only entry point. |
| 4 | No Debian package is modified. Zethro adds packages, files next to Debian's, and tools. |
| 5 | A setting, a package or a file enters the system only after its chapter names it, with the rule ID in a comment. |
| 6 | Requirements are not edited to fit the work; a requirement that cannot be met is reported with the reason. |
| 7 | Security checklist SC-01 to SC-13 on every line: allow-list validation, argument vectors, checksums before unpacking, atomic validated writes, no secrets in logs. |
| 8 | A security setting is never weakened to make a test pass; the test or the chapter is corrected, with the reason. |
| 9 | Plain ASCII in code, configuration and documents. |
| 10 | `main` moves only by merging an accepted increment. Nothing is pushed to a public remote without the project owner's instruction. |
| 11 | A test that cannot run on this machine (no QEMU, no hardware) is reported as not run, never as passed. |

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
| Orbi | Agent host offshore (Geneva): builds, quick matrix, increment branches. NiPoGi H2, i7-14650HX, 32 GB. |
| Fury | Agent host at home (Bucharest), same role as Orbi; also the nightly full matrix and package builds. HP ZBook Fury 16 G10, i7-13850HX, 64 GB. |
| Cloud | Repository of record (Hetzner, Debian 13); the only path between Orbi and Fury; website and apt repository publication |
| Repository of record | The cloud git server; increments are pushed there as `dev/<increment>`; the project owner merges |
| Test machines | Physical installs for the hardware checklist; never the repository's only copy of anything |

## 5. When blocked

| Situation | Do |
|---|---|
| A Debian fact (package name, version, file path) is uncertain | Verify it on a Debian 13 system or in the Debian package tracker; record it in the chapter with the mark V; never guess into a package list |
| The chapter and the plan disagree | Stop; report both texts |
| A hardening setting breaks a required function | Report; propose the relax instruction; do not drop the setting silently |
| The increment is larger than its size | Deliver the part that stands alone and passes; say what remains |
