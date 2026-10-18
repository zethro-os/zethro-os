# Evidence docs-review-2 Documents review round 2

Branch `dev/docs-review-2`, created from `main` after the merge of D02.1 (`9132d95`). Size S,
documents only. Date 2026-10-18. Edit 31 binds every commit of this increment, this file
included.

## 1. Checks

```
$ git diff --name-only main | grep -v '\.md$'
(none: documents only)
$ zig build lint
lint: 509 files, 0 findings
```

Every file touched has its revision line raised and a row in its revision table.

## 2. Edit 13, the package relations (V)

On the build machine, Debian 13 with the 13.7 index:

```
$ apt-cache depends shim-signed
shim-signed
  PreDepends: debconf
 |Depends: debconf
  Depends: <debconf-2.0>
  Depends: mokutil
  Depends: shim-signed-common
 |Depends: grub-efi-amd64-bin
  Depends: systemd-boot
  Depends: shim-helpers-amd64-signed
 |Depends: grub2-common
  Depends: systemd-boot
$ apt-cache show grub-efi-amd64-signed
Package: grub-efi-amd64-signed
Version: 1+2.12+9+deb13u2
Depends: grub-common (= 2.12-9+deb13u2)
Recommends: shim-signed
$ apt-cache show shim-signed
Package: shim-signed
Version: 1.51~1+deb13u1+16.1-2~deb13u1
Depends: debconf (>= 0.5) | debconf-2.0, mokutil, shim-signed-common (>= 1.51~1+deb13u1),
 grub-efi-amd64-bin | systemd-boot, shim-helpers-amd64-signed (>= 1+15.8+1),
 grub2-common (>= 2.06-6) | systemd-boot
$ apt-cache show grub-efi-amd64
Package: grub-efi-amd64
Version: 2.12-9+deb13u2
Depends: debconf (>= 0.5) | debconf-2.0, grub-efi-amd64-bin (= 2.12-9+deb13u2),
 grub2-common (= 2.12-9+deb13u2), ucf
```

The same relations in the index of the base image, DVD-1 13.0.0 (`shim-signed` 1.47+15.8-1,
`grub-efi-amd64-signed` 1+2.12+9, `grub-efi-amd64` 2.12-9): no Recommends on
`grub-efi-amd64`, `shim-signed` depending on `grub-efi-amd64-bin | systemd-boot`,
`grub-efi-amd64-signed` recommending `shim-signed`.

Result: `shim-signed` neither depends on nor recommends `grub-efi-amd64-signed`, and
`grub-efi-amd64` declares no Recommends; only `grub-efi-amd64-signed` recommends
`shim-signed`. Nothing brings in the signed image, so `uefi.list` names it. The PK-05 sentence
of 02-base said the signed image "comes as a Recommends"; that was wrong, and the
explanation of finding 4 in `evidence/D01.2.md` (sec. 4) carried the same error, now
replaced (sec. 4.5). The fix of D01.2 stands; only its stated cause changed.

## 3. Edits

Applied: as the brief words it. Adapted: the intent applied to the current text, with the
reason.

| # | File, anchor | Result |
|---|---|---|
| 1 | REQUIREMENTS R-PIPE-03 | Applied; the 01-overview budget row keeps citing R-PIPE-03 |
| 2 | REQUIREMENTS D-08 | Applied; no chapter lists the C libraries, so nothing else changed |
| 3 | REQUIREMENTS sec. 7 | Adapted: `theme.zig` does not exist yet (`theme/render.py` until D03.2), so the row names it as coming with D03.2; the row also names `setup.zig`, `image.zig` and `matrix.zig`, `lint.zig`, `image_build.zig` as they exist; rows for `docs/PROCESS.md` and `evidence/` added |
| 4 | REQUIREMENTS R-INST-07 | Applied |
| 5 | REQUIREMENTS D-07 | Applied; the same statement in R-SEC-05 and in the threat table of 07-security follows |
| 6 | REQUIREMENTS R-NET-02 | Applied |
| 7 | REQUIREMENTS sec. 0 | Applied |
| 8 | REQUIREMENTS Chk column | Applied |
| 9 | 01-overview, budgets | Applied |
| 10 | 02-base, D-06 note | Applied |
| 11 | 02-base, Starship row | Applied; the path follows edit 19 |
| 12 | 02-base sec. 2 | Applied by defining `server-only.list`, and `uefi.list` and `bios.list`, which `conf/packages/` holds |
| 13 | 02-base PK-05 | Applied from the output of sec. 2 |
| 14 | 03-installer step 9 | Applied; the chapter has no files table, so nothing else |
| 15 | 04-desktop, Panel row | Applied: the top bar ends with battery, the bottom panel's right end is tray and clock; R-DESK-01 does not quote the layout |
| 16 | 04-desktop, boot menu row | Applied |
| 17 | 05-shell-tools, Aliases row | Applied |
| 18 | 05-shell-tools, Python row | Applied |
| 19 | 05-shell-tools, Prompt row | Adapted: L-04 is the limit that names Starship (L-03 names Zig and Lite XL); the 02-base upstream table took the same path; no R-TOOL row repeats it |
| 20 | 06-network, Resolver row | Adapted: the settings are in the drop-in of 03-installer ST-09, read as part of `resolved.conf` |
| 21 | 06-network SS-01 | Applied |
| 22 | 07-security, input chain | Applied |
| 23 | 07-security, Mounts row | Applied |
| 24 | 07-security, Entropy row | Applied |
| 25 | 08-pipeline sec. 5 | Applied |
| 26 | 08-pipeline, `pkg` row | Applied |
| 27 | 08-pipeline line 5 | Adapted: the builder calls `xorriso`, `debconf-set-selections`, `ssh-keygen`, `curl` and `dpkg-deb`; it keeps the base image's boot records, so it calls none of `isolinux`, `syslinux-common`, `grub-efi-amd64-bin`, `mtools`, `dosfstools`; the QEMU packages of `docs/BUILD.md` are named too |
| 28 | 08-pipeline RP-01 | Applied by deleting the clause: no chapter requires exact Debian dependencies |
| 29 | 09-testing sec. 3 | Applied |
| 30 | 08-pipeline sec. 1 | Applied |
| 31 | PROCESS rules 14 and 15 | Applied; the sentence on the commit-msg hook kept, narrowed to the trailer; the plan's restatement of the sizes also says working time |
| 32 | `evidence/D01.2.md`, `evidence/D02.1.md` | Applied: run times of the build output, the totals, the time column of the D01.2 cells and the budget line removed; the 900 s and 3600 s limits stay, being settings, not durations of work |
| 33 | docs/PROCESS.md | Applied: builder, build host |
| 34 | 07-security SS-04 | Adapted: SS-04 is in 06-network; the wording of `evidence/D02.1.md` sec. 7 |

## 4. Delivery note

### 4.1 Result

The 34 edits of the brief are in the documents: 29 applied, 5 adapted (3, 19, 20, 27, 34).
No code, configuration or test changed. Pushed as `dev/docs-review-2`, not merged.

### 4.2 Files

`docs/PROCESS.md` (rev 4), `docs/REQUIREMENTS.md` (rev 7), `docs/execution_plan.md` (rev 10),
`docs/spec/01-overview.md` (rev 3), `02-base.md` (rev 6), `03-installer.md` (rev 8),
`04-desktop.md` (rev 3), `05-shell-tools.md` (rev 3), `06-network.md` (rev 5),
`07-security.md` (rev 3), `08-pipeline.md` (rev 7), `09-testing.md` (rev 8),
`docs/STYLE.md` (rev 5), `evidence/D01.1.md`, `evidence/D01.2.md`, `evidence/D02.1.md`,
`evidence/docs-review-1.md`, and this file.

### 4.3 Explanation

Each edit was applied to the text its anchor names, checked to occur once before it was
replaced. Edit 13 was written from the package relations in sec. 2.

### 4.4 Deviations

| # | Deviation | Authority |
|---|---|---|
| 1 | No status row for this increment in the plan | As in round 1 |
| 2 | Edits 5, 19, 31 carried to the other places that state the same thing | Edits 5 and 19 ask for it ("wherever", "R-TOOL-xx"); the plan restates rule 14 |

### 4.5 Open items for the project owner

None. The four items of the first delivery were closed by instruction of the project owner
in a second commit on this branch:

| # | Item | Done |
|---|---|---|
| 1 | "Agent" for the party doing the work | D-12 "build hosts"; `docs/STYLE.md` A8 and its last section ("builder"); `evidence/D01.1.md` and `evidence/docs-review-1.md` name only the file `docs/PROCESS.md`, which stays. A8 cited R-SEC-06, the second security review in the Core standard but the Lynis requirement here; no rule of this repository requires a second review, so the citation is removed and the sentence kept (STYLE rev 5) |
| 2 | Duration figures in `evidence/D01.1.md` and `evidence/docs-review-1.md` | The run times of the runner's report lines and of the two matrix lines removed; the limits of 3600 s and 600 s stay |
| 3 | 02-base, Lite XL row | "version pinned in `conf/upstream.zon`" |
| 4 | `evidence/D01.2.md` sec. 4, finding 4 | The cause replaced by the package relations of sec. 2 |

### 4.6 Requirements

No state changed. Text changed by the brief: R-PIPE-03, D-07, D-08, R-INST-07 (source),
R-NET-02, R-SEC-05 (as D-07).
