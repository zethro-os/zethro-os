# Coding Manner

Revision 1, 2026-10-17. The professional discipline of Linux kernel development, stated for
the Zig code of this repository. HACKING.md holds the checkable rules; this file holds the
manner behind them. Where the two disagree, HACKING.md wins.

## Architecture and style

| # | Rule |
|---|---|
| 1 | Lean and direct: straightforward control flow, low overhead, no abstraction that does not remove a repeated decision. One mechanism per concern. |
| 2 | Formatting is `zig fmt`; it is not discussed. Layout follows the kernel standard's ZG section. |
| 3 | Naming as the Zig standard library: `snake_case` for functions and variables, `TitleCase` for types, `SCREAMING_CASE` only for comptime constants that stand for hardware or protocol facts. Names say what a thing is, not how it is used. |
| 4 | Never reinvent what the platform provides. Debian's C libraries, the kernel's own interfaces and the Zig standard library are used as they are (LG-02); a wrapper exists only to add a check or a type. |

## Memory and resources

| # | Rule |
|---|---|
| 5 | Functions are small and single-purpose (CS-04); stack buffers are bounded and sized by a named constant; nothing large lives on the stack. |
| 6 | Errors are error unions, never sentinel values; cleanup is `defer` and `errdefer` at the point of acquisition, so every exit path releases what it took. A function that can fail says so in its signature. |
| 7 | Every byte from outside the process (profile, socket, file, network, environment) is untrusted until a typed validator has accepted it (ZC-04, TB-02). Buffers are bounded; lengths are checked before use; integers that come from input are range-checked. |

## Concurrency and assumptions

| # | Rule |
|---|---|
| 8 | Every lock, atomic, shared buffer and ordering assumption is documented at its declaration: what it protects, who may hold it, in what order with others. Hardware and kernel-version assumptions are stated in the file header with their reference. |
| 9 | Concurrency is the minimum that the design needs: processes and file descriptors before threads, threads before shared state, a single lock before clever lockless code. Lockless structures appear only with a measurement that justifies them. |
| 10 | Builds are ReleaseSafe: bounds, overflow and null checks stay on in production. No `unreachable` on a path that input can reach; no `@ptrCast` without a comment stating why the cast is sound. |

## Quality and conciseness

| # | Rule |
|---|---|
| 11 | The shortest correct path. No redundant validation of already validated data, no defensive code against impossible states, no feature without a requirement. |
| 12 | Comments carry signal: why, invariants, edge cases, ownership, ordering. They never restate the code and never name a person, host or conversation (CS-01, CS-02). |
| 13 | Zero warnings: `zig build` with warnings as errors; no temporary prints, no commented-out code, no TODO without an increment that owns it. |
| 14 | Verification before review: `zig fmt --check`, `zig build check` (lint, unit tests, escape or matrix tests), and for the Core the second-agent security review of R-SEC-06. |
| 15 | Upstream manner: one change per commit, subject `area: summary`, body with the why and the requirement IDs, attribution trailers as AGENTS.md states. Code is written as if the next reader is a stranger in five years. |

## Output of an agent

Code only, complete and compiling; comments where the rules above ask for them; the
evidence of rule 14 attached to the increment. No commentary about the code in the code.
