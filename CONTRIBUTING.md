# Contributing to Zethro OS

| Step | Where |
|---|---|
| Find the increment the change belongs to; work outside an increment is agreed first. | `docs/execution_plan.md` |
| Read the chapters the increment names. A setting or a package enters the system only after its chapter says so. | `docs/spec/` |
| Read the standard. | `docs/STANDARD.md` |
| Branch `dev/<increment>` from `main`; tests and expectation files first; then the code and configuration; documents in the same branch. | - |
| `zig build check` before delivery; the delivery note in six parts (result, files, explanation, evidence, deviations, requirements). | Kernel plan section 2.2 |
| Review by the project owner; `main` moves only by merging an accepted increment. | - |

Commits: `area: summary`, imperative, at most 50 characters; body says why and cites
requirement IDs. Never commit build output, keys or secrets. Every own file starts with
`SPDX-License-Identifier: BSD-2-Clause`. Debian packages keep their own licenses and are
never modified in this repository.
