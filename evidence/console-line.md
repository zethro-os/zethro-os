# console-line: a doctor line lost on the console in the options cell

Row `console-line` (1.0.2): in the full matrix of D10.18 the options cell failed once, its
doctor line `ok   R-INST-02 UEFI: the ent` running into the next line and `R-INST-03` never
seen (`evidence/D10.18.md` sec. 6). This is the cause as far as the captures show it, and the
proposed fix. No code is changed.

## 1. What the captures hold

All 15 logs of the options cell kept under `/store/zethro/build` (the runs of D10.14 to H-43).

| Count | Of 15 logs |
|---|---|
| The doctor's console stretch holds a terminal reset (`ESC[!p`, `ESC]104`, `ESC[?7h`) | 14 |
| One console line holds two kernel-style timestamps, that is, a line cut and the next one begun | 4 (D10.14, D10.17, D10.18, H-43) |
| Of those 4, the cut line was one the cell expects | 1 (D10.18), the failed run |

The same reset and cut appear nowhere in the 14 other cells that read the doctor over SSH:
the doctor's lines on the console exist only in the options cell, whose strict profile turns
SSH off (MX-17). The lines are journald's console copy of the test image's
`zethro-test-doctor.service` (`StandardOutput=journal+console`, `tools/testimage.zig`), the
`[ seconds] zethro-doctor[pid]:` prefix being journald's.

In the failed run the reset arrives 1.5 ms after the doctor's first line, after five lines
of the burst; the sixth is cut after `the ent`, the rest of it and the next check's line are
not in the raw capture either (`raw` and `log` agree).

## 2. Cause

Not proved. What the captures establish: the console (ttyS0) is reset in the middle of the
doctor's burst in 14 of 15 runs, and the lines queued at that instant are lost in 4 of 15.
A terminal reset of a tty flushes what is queued for it, which fits a cut line and a missing
one; the run that failed was the one where the lost line was an expected one. The reset is
issued by something that runs on the console during the first boot's last seconds; the
captures hold the console only, not the guest's journal, so which unit it is is not shown.
The second burst of the same kind, at 2 to 9 s, is the boot's own and loses no expected line.

## 3. Proposed fix, not made

In the test image's unit only (`tools/testimage.zig`), write the report to the terminal
itself, blocking, in place of journald's copy: `StandardOutput=tty`, `StandardError=tty`,
`TTYPath=/dev/ttyS0`. A blocking write is not dropped; a reset after it loses nothing already
sent. The cell's `expect` lines are substrings, so the missing journald prefix changes none.
It is not made because nothing here can show it works: the loss happens in 1 run of 15 and a
passing run proves nothing, and the unit's text is under test in `tools/pkg_test.zig` and
`tools/testimage.zig`. To prove the cause first, the options cell can keep the guest's journal
(`journalctl -b -o short-precise`) on its console after the login line, or the cell can be run
15 times with the change.

## 4. Builder decisions, owner to confirm

| # | Decision | Reason |
|---|---|---|
| 1 | No code change | The cause is not established and a fix cannot be shown to work in one run; the brief asks for the cause and a proposed fix when the diff cannot be proved small and right |

## 5. Commands

| Command | Result |
|---|---|
| `grep` over 539 logs and 15 options-cell logs for the reset sequence and for two timestamps in one line | the counts of sec. 1 |
| Quick matrix | not run: no code changed |
