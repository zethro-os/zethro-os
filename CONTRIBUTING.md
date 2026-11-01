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
requirement IDs. Never commit build output, keys or secrets. Every own code and
configuration file starts with `SPDX-License-Identifier: Apache-2.0`, then
`Copyright 2026 George Vasilache <george@zethro.pro>`, each in the file's comment syntax
(R-DOC-01); `zig build lint` checks both. Debian packages keep their own licenses and are
never modified in this repository.

## Licence and sign-off

Zethro OS is under the Apache License, Version 2.0 (`LICENSE`, `NOTICE`); a contribution is
accepted under the same licence (its section 5). The names and marks are the project
owner's and are not licensed (`docs/TRADEMARK.md`).

Every commit of a contribution certifies the Developer Certificate of Origin below, by a
line with the contributor's real name and address:

```
Signed-off-by: Ada Lovelace <ada@example.org>
```

`git commit --signoff` writes it. The line stands in the commit message's last paragraph,
before the project's trailer `Authored-By: Geo & team`, which closes every commit message
(`docs/PROCESS.md` rule 15); a pull request whose commits lack the line is not merged.

```
Developer Certificate of Origin
Version 1.1

Copyright (C) 2004, 2006 The Linux Foundation and its contributors.

Everyone is permitted to copy and distribute verbatim copies of this
license document, but changing it is not allowed.


Developer's Certificate of Origin 1.1

By making a contribution to this project, I certify that:

(a) The contribution was created in whole or in part by me and I
    have the right to submit it under the open source license
    indicated in the file; or

(b) The contribution is based upon previous work that, to the best
    of my knowledge, is covered under an appropriate open source
    license and I have the right under that license to submit that
    work with modifications, whether created in whole or in part
    by me, under the same open source license (unless I am
    permitted to submit under a different license), as indicated
    in the file; or

(c) The contribution was provided directly to me by some other
    person who certified (a), (b) or (c) and I have not modified
    it.

(d) I understand and agree that this project and the contribution
    are public and that a record of the contribution (including all
    personal information I submit with it, including my sign-off) is
    maintained indefinitely and may be redistributed consistent with
    this project or the open source license(s) involved.
```
