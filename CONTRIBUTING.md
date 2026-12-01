# Contributing to Zethro OS

We work in increments. Each change belongs to one increment in `docs/execution_plan.md`, and
work outside an increment is agreed with the project owner first.

## Before you write code

Read the chapters that the increment names in `docs/spec/`. A setting or a package enters the
system only after its chapter says so, with its rule ID in a comment. Read `docs/STANDARD.md`
for the code rules. We do not modify a Debian package. We add packages next to Debian's.

## Branches and tests

Branch `dev/<increment>` from `main`, for example `dev/D10.19`. Write the tests and the
expectation files first, see them fail, and then write the code and configuration. Put the
documents in the same branch.

Run `zig build check` before you open a pull request. It runs the lint, the validation, the
unit tests and the quick matrix. A pull request that touches an image or the installer also
needs the full matrix, `zig build matrix`, run on a build host, and its result goes in the
evidence file.

## Evidence

Every increment ends with `evidence/<increment>.md`. It lists the commands we ran, their
result lines and the matrix cells by identifier. A claim without its evidence line is not
accepted. A test that we could not run is reported as not run.

## Code rules

The code rules are rule 16 of `docs/PROCESS.md`. In short, the diff is the smallest one that
meets the rule. Every input is validated before use. Programs run by argument vector, never by
a shell. Files are under four hundred lines, functions under sixty, and lines under one hundred
columns. Own code starts with the SPDX line of Apache-2.0 and the copyright line, which
`zig build lint` checks. The copyright holder's name in `NOTICE` and copyright lines is not a
private name.

## Commits

The commit author is `Geo <zethro.nest@gmail.com>`, the public identity of the project
(`docs/PROCESS.md` sec. 5). Each commit message ends with the trailer
`Authored-By: Geo & team`, and nothing else after it. A commit-msg hook enforces the trailer.
The message has an imperative summary of at most fifty characters, and a body that says why
and cites the requirement IDs. Never commit build output, keys or secrets.

## Pull requests

Use the pull request template. Each pull request names its increment, gives its diff size in
lines and links its evidence file. The project owner reviews and merges. We merge only an
accepted increment into `main`.

## Licence

Zethro OS is under the Apache License, Version 2.0, as `LICENSE` and `NOTICE` say. A
contribution is accepted under the same licence, as section 5 of that licence describes. The
names and marks belong to the project owner and are not licensed, as `docs/TRADEMARK.md`
explains.
