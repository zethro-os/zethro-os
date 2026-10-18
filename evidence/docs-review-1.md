# Evidence docs-review-1 Documents review round 1

Branch `dev/docs-review-1`, created from `dev/D01.2` (`6762567`) by instruction of the
project owner; the brief's first lines say "on main after D01.2 is merged", and the owner's
instruction to branch from `dev/D01.2` decides. Size S, documents only. Date 2026-10-18.

## 1. Checks

```
$ git diff --name-only dev/D01.2 | grep -v '\.md$'
(none: documents only)
$ zig build lint
lint: 487 files, 0 findings
$ zig build check -Dbase=/store/debian-13.0.0-amd64-DVD-1.iso -Dcache=/store/zethro/cache
run exe matrix success          (uefi-server-fresh)
run exe matrix success          (bios-server-fresh)
Build Summary: 20/20 steps succeeded
```

Every file touched has its revision line raised and a row in its revision table. The
chapters, the plan and `docs/PROCESS.md` had no table; each received one, which also records the
earlier revisions of D01.1 and D01.2 that had raised the line without a row. `docs/PROCESS.md`
had no revision line; it received one (revision 2).

## 2. Edits

Applied: as the brief words it. Adapted: the intent applied to the current text, with the
reason.

| # | File, anchor | Result |
|---|---|---|
| 1 | REQUIREMENTS D-08 | Applied |
| 2 | REQUIREMENTS D-12 | Applied |
| 3 | REQUIREMENTS, R-INST-07 after R-INST-06 | Applied |
| 4 | REQUIREMENTS, R-PIPE-08 after R-PIPE-07 | Applied |
| 5 | REQUIREMENTS, release 0.6 | Applied |
| 6 | 01-overview budget table and paragraph | Applied |
| 7 | 02-base line 6 | Applied |
| 8 | 02-base `conf/upstream.zon` line | Applied |
| 9 | 02-base UP-01 | Applied |
| 10 | 02-base, boot loader citation | Adapted: no change needed. Since D01.2 the System group no longer names these packages; the Boot loader row cites PK-05 and names `grub-efi-amd64`, `grub-efi-amd64-signed`, `shim-signed`, `efibootmgr` and `grub-pc` (not `grub-pc-bin`, a dependency of `grub-pc`), installed through a preseed per firmware |
| 11 | 03-installer partitioning row | Applied |
| 12 | 03-installer IN-01 | Applied; open item 1 |
| 13 | 04-desktop line 3 | Applied |
| 14 | 04-desktop LK-01 | Applied |
| 15 | 05-shell-tools SH-04 | Applied |
| 16 | 06-network line 15 | Applied |
| 17 | 06-network NP-04 | Applied; 07-security Services agrees (avahi masked on the server, kept on the desktop) |
| 18 | 06-network fail2ban row | Applied; 07-security does not state the jail, so nothing there |
| 19 | 07-security Network row | Applied |
| 20 | 07-security input chain | Applied |
| 21 | 07-security Mounts row | Applied |
| 22 | 07-security FW-03 | Applied, appended to FW-03, which already names ufw and firewalld as not active |
| 23 | 08-pipeline image name | Applied; open item 5 |
| 24 | 09-testing sec. 2 | Applied with the two exclusion rules the brief names: 64 combinations, 16 excluded by "no desktop at 2 CPUs and 2 GiB", 12 more by "update path only with DHCP", 36 cells. The rule is MX-01; open item 4 |
| 25 | 09-testing sec. 3 keywords | Adapted: `forbid` and `allow` match lines containing the text, as the kernel format and `tools/expect.zig` do; the brief's "a pattern" and "an exact line" would describe a different tool. Open item 2 |
| 26 | 09-testing AppArmor line | Applied |
| 27 | 09-testing SSH line | Adapted: the image builder generates the key per build (03-installer IN-06), not the runner per run. Open item 3 |
| 28 | 09-testing coverage rule | Applied |
| 29 | Plan, sizes (line 37) | Applied |
| 30 | Plan, Starship | Adapted: the text is in D02.2 task 1, not "D05.x" |
| 31 | Plan, D06.1 task numbers | Applied: rows 1, 3, 2 renumbered 1, 2, 3 in their order |
| 32 | Plan, D06.1 Evidence T | Applied |
| 33 | Plan, D08.1 Evidence H | Applied |
| 34 | STANDARD ZT-04 | Applied |
| 35 | PROCESS GitHub and Mirror rows | Applied |

## 3. Delivery note

### 3.1 Result

The 35 edits of the brief are in the documents: 31 applied, 4 adapted (10, 25, 27, 30). No
code, configuration or test changed. `zig build check`
passes. Pushed as `dev/docs-review-1`, not merged.

### 3.2 Files

`docs/PROCESS.md` (rev 2), `docs/REQUIREMENTS.md` (rev 5), `docs/STANDARD.md` (rev 4),
`docs/execution_plan.md` (rev 2), `docs/spec/01-overview.md` (rev 2), `02-base.md` (rev 4),
`03-installer.md` (rev 4), `04-desktop.md` (rev 2), `05-shell-tools.md` (rev 2),
`06-network.md` (rev 2), `07-security.md` (rev 2), `08-pipeline.md` (rev 3),
`09-testing.md` (rev 4), and this file.

### 3.3 Explanation

The edits were applied by one script that asserted every anchor before writing, so none
landed on the wrong text. Three prose paragraphs were rewrapped for CF-05.

### 3.4 Deviations

| # | Deviation | Authority |
|---|---|---|
| 1 | Branched from `dev/D01.2`, not from `main` after the merge | Project owner's instruction |
| 2 | Revision tables added where a file had none, with its earlier revisions | The brief asks for a row in every file |
| 3 | No status row for this increment in the plan | The brief: "No other change" |

### 3.5 Open items for the project owner

None open. The five items of the first delivery were answered by the project owner; sec. 4.

### 3.6 Requirements

Two added (R-INST-07, R-PIPE-08), state O. No state changed.

## 4. Owner answers

The project owner answered the five open items of the first delivery on 2026-10-18. One
further commit on `dev/docs-review-1` applies them; documents only.

| # | Item | Answer | Applied in |
|---|---|---|---|
| 1 | Edit 12, IN-01 sizes | The document states what the test does: 16, 256 and 8192 GiB. The sizes 32, 120 and 1024 enter the test in D06.1 | 03-installer IN-01 (rev 5); plan D06.1 task 1 (rev 3) |
| 2 | Edit 25, matching | Keep "a line containing the text" for both, stated in sec. 3 | 09-testing sec. 3 (rev 5) |
| 3 | Edit 27, test key | The image builder generates the key per build; it exists only in test images; never committed (IN-06) | 09-testing sec. 3 (rev 5) |
| 4 | Edit 24, MX-01 check | Acceptable; the check arrives with D08.1 | 09-testing MX-01 (rev 5); plan D08.1 Closes (rev 3) |
| 5 | Edit 23, `<version>` | No increment: the version in `build.zig.zon`; a release tag equals it | 08-pipeline task 6 (rev 4) |

```
$ git diff --name-only 08f2b03 | grep -v '\.md$'
(none: documents only)
$ zig build lint
lint: 488 files, 0 findings
```
