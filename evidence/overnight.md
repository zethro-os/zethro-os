# Overnight log

One line every two hours while the builder works without the project owner (overnight
mode, decision of the project owner, 2026-10-29): the time, the increment, its state.

| Time (UTC) | Increment | State |
|---|---|---|
| 2026-10-29 01:05 | D08.1 | Code committed; quick matrix 3 of 3 ok at `bc759ef`; the full matrix running |
| 2026-10-29 02:55 | D08.1 | Full matrix runs 1 and 2: 21 and 28 of 30 ok, failures in R-BASE-03 memory readings outside its conditions; fixed; run 3 running at `6c141ac` |
| 2026-10-29 04:00 | D08.1 | `review`: full matrix 30 of 30 and quick matrix 3 of 3 at `6c141ac`; D08.2 next |
| 2026-10-29 05:25 | D08.2 | Code committed: screenshot cells (UEFI and BIOS seen by hand), GRUB font, checklist; the iperf3 question found and answered; full matrix next |
| 2026-10-29 07:00 | D08.2 | Full run 32 of 32 at `44a2c2b`; GRUB fonts under Secure Boot found refused, DejaVu withdrawn, the image menu themed again; final full run next |
| 2026-10-29 07:35 | D08.2 | `review`: nightly run 32 of 32 at `a202ebd`, quick 3 of 3; D09.1 next |
| 2026-10-29 07:47 | D09.1 | `review`: the site from the repository, every page checked; quick 3 of 3 at `4dd6845`; D10.1 next |
| 2026-10-29 07:49 | D10.1 | Blocked, not started: sched_ext absent from Debian 13's kernel (R-RT-01), R-SEC-10 against the six questions, the release key, the hardware checklist; evidence/D10.1.md |
| 2026-10-29 13:35 | D10.1 | Owner's D10 decisions in; specification, tests and code committed; quick matrix next |
| 2026-10-29 16:42 | D10.1 | Nightly 26 of 34 at `83e74d6`, then 33 of 34 at `580bd89`: the options cell waited for the disc in the late command; fixed at `f19c865`, final nightly running |
| 2026-10-29 17:45 | D10.1 | Nightly 33 of 34 at `f19c865`: the options cell failed a third time; stopped by PROCESS rule 12, fourth fix `179e5ff` not run; quick 3 of 3 at `179e5ff`; D10.2 next |
| 2026-10-29 18:24 | D10.2 | Tooling done; point release reproduced the pin and lock; stage, publish and verify passed at the test address; `zig build release` waits on D10.1's options cell; stopped before D10.3 |
| 2026-10-29 21:57 | D10.1, D10.2 | Owner allowed a fourth run of the options cell: nightly run 4 at `ff9dc20` running; the doctor names a busy process by its command line (`d45471e`); rehearsal from a fresh clone next |
| 2026-10-30 00:04 | D10.1, D10.2, D10.4 | Options cell run 4 failed (USBGuard without a USB bus), fifth fix `ce03a1b` not run, rule 12; D10.4 four cells by memory: full matrix 3702 s to 2777 s; runbook in the admin guide; D10.4 in review |
| 2026-10-30 10:05 | D10.1, D10.2, D10.4 | Owner allowed a fifth run: run 5 at `de7ecb1`, options cell passed, a desktop update cell 833 MiB of 800 once; rehearsal from a fresh clone 57 min, `zig build release` 34 of 34; D10.1 and D10.2 in review; stopped before D10.3 |
| 2026-10-30 14:30 | D10.3 | Signing request specified, tested and built (`5d6decf`); version 1.0.0; quick 74 of 74 at `ac49687`; waiting for the owner to create zsigner's test key |
| 2026-10-30 16:15 | D10.3 | Rehearsal up to its request: release 2689 s, 90 of 90, matrix 34 of 34; two gpg faults fixed on the way; waiting for zsigner's two signatures |
| 2026-10-30 17:50 | D10.3 | Rehearsal done: adopt 1 s, publish 4 s, verify passed from the test address; four tampered signatures refused; next the licence documents and the host guide |
| 2026-10-30 18:30 | D10.3 | Apache-2.0 with NOTICE, DCO, trademark policy; 294 SPDX lines; quick 74 of 74 at `0a88062`; host guide `e0091b0`; stopped for the tag v1.0.0 |
| 2026-10-31 06:30 | D10.5, D10.6 | D10.5 full 34 of 34, in review; D10.6 the system names itself, full 34 of 34 at `1462b26`, in review; version 1.0.1; stopped for the merge and the tag v1.0.1 |
| 2026-10-31 14:00 | D10.6, D10.7 | H1's probe read, keymap, memory and boot time settled; D10.7 the commands, the updater's two failures, the prompt's git, full 34 of 34 at `d1c8d79`, in review; stopped for the merge and the tag v1.0.1 |
| 2026-11-01 01:00 | D10.8 | The copyright line in 320 files and the lint, the manual pages' AUTHOR and COPYRIGHT, the addresses, the expert entry with custom partitioning; full 34 of 34 at the second run; in review; stopped for the merge and the tag v1.0.1 |
| 2026-11-01 05:45 | Sweep, website page, web assets | The sweep of the tree and the history in `evidence/sweep-1.0.md`; the configuration page against 1.0.1, two statements wrong and one partly, in `evidence/website-config-1.0.1.md`; the five web assets rendered for the project owner; stopped for the report |
| 2026-11-02 04:00 | D10.11 | The step apt installs a newly listed Zethro package and the doctor warns on pending ones; quick 82 of 82, full 36 of 36 at `0b16805`; in review |
| 2026-11-02 04:00 | D10.12 | The thirteen findings of the test host: boot order, greeter after stage 2, quiet console, greeter session, Blueman, desktop memory on hardware, doctor under 3 s, PATH, panel, Go Back; quick 82 of 82, full 36 of 36 at `27ea15f`; the checklist H-14 to H-25 for the test host; in review |
| 2026-11-02 23:15 | D10.15 | full matrix 36/36 from a fresh clone; evidence written |
| 2026-11-14 00:30 | H-44 | The H-43 hook installed for every entry, from encrypt.sh; quick matrix passed, the encrypted default cells among them; the default path as shipped is not affected, a second pass needs a failed step; in `evidence/H-44.md` |
| 2026-11-14 00:51 | H-41 | R-INST-05 proves what / is on, a plain root warns; exit 2 passes the SSH phase; the Secure Boot line in the install guide; quick matrix passed; 147 lines against 80, in `evidence/H-41.md` |
| 2026-11-14 00:26 | console-line | The lost doctor line: the console is reset inside the doctor burst in 14 of 15 options-cell runs, a line is cut in 4; cause not proved, a one-unit fix proposed, no code; in `evidence/console-line.md` |
| 2026-11-14 00:51 | why-check | zethro why asked for every Zethro-written file: 83 on the server cell, 319 on the desktop cell, 0 unanswered; quick matrix passed; in `evidence/why-check.md` |
| 2026-11-14 23:44 | H-47 | The menu button icon: whiskermenu 2.9.2 reads xfconf, not the rc file, so the panel default names `button-icon`; existing users keep Xfce's icon until the panel file is reset (release notes); quick matrix passed; in `evidence/H-47.md` |
| 2026-11-15 01:23 | H-48 | apt's timers disabled and stopped before the mask, their failed state reset by name; unit test for the order; two rows planned (rfkill, rtkit); quick matrix passed; in `evidence/H-48.md` |
| 2026-11-15 01:34 | H-49 | The desktop's lid suspends on battery and mains, locks on sleep, blanks at 10 minutes (HD-20); light-locker was already installed; quick matrix passed; the proof is the owner's laptop; in `evidence/H-49.md` |
