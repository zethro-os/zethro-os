# QEMU matrix

The cells of 09-testing sec. 2, one expectation file each, run by `tools/matrix.zig`.

## Running

| Command | Does |
|---|---|
| `zig build check -Dcache=<dir> [-Dbase=<base image>]` | Lint, unit tests, the test images of the quick cells and the quick matrix |
| `zig build matrix -Dcache=<dir> -Drelease-key=<public key>` | The full matrix (the key is the published one, which the previous release's build pins, 09-testing MX-12), then `zig-out/matrix/report.md`; fails when a cell failed (09-testing MX-15) |
| `zig build matrix-list` | The full matrix's cells, one per line (MX-01) |
| `zig-out/bin/matrix --cell ... ` | One cell by hand, after `zig build`, which installs the current runner; the options are those `build_matrix.zig` passes. V, D03.1: a runner left in `zig-out/bin` from before D02.1 lacks `restrict=on`, and its cell reaches the network |

A cell's name is `<firmware>-<edition>-<memory>-<encrypted or plain>-<dhcp or static>-<path>`
(09-testing MX-11), its list in `tools/cells.zig`, its expectation file
`tests/matrix/<cell>.expect`; the shared lines are in `tests/matrix/parts/`, which the files
`include`. Each cell installs unattended on the serial console, reboots into the installed
system, runs stage 2 on its first boot from the image's pool (IN-07), and over SSH runs
stage 2 again, which must change nothing, and the doctor, which must pass.

The quick matrix (09-testing sec. 2) is three cells, each with 4 CPUs and a 16 GiB disk:

| Cell | Firmware | Memory | Disk, network |
|---|---|---|---|
| `uefi-server-2g-encrypted-dhcp-fresh` | UEFI, Secure Boot on | 2 GiB | encrypted, DHCP |
| `bios-desktop-8g-plain-static-fresh` | BIOS | 8 GiB | plain, static 10.0.2.20/24 |
| `uefi-server-2g-encrypted-dhcp-update` | UEFI, Secure Boot on | 2 GiB | encrypted, DHCP; then `zethro-update` to `<version>+t1` and its undo (MX-10) |

The full matrix is the 30 cells of 09-testing sec. 2: every firmware, edition, memory,
encryption and network of a fresh install, a desktop at 8 GiB only, and six cells that
install the previous release's test images and update them to this tree (MX-12). The
previous release, `conf/matrix.zon`, is built from its tag into `<cache>/previous` by
`zig-out/bin/previous`, with its own build, and its packages with this tree's go into
`zig-out/previous-repo`. Each fresh cell installs the test image of its variant, one of
eight (MX-13), built once per run; the options cell installs the ninth. Each cell writes
`zig-out/matrix/<cell>.result`, its report, and up to four run at once; `matrix report` then
writes `report.md`, a row per cell.

Three screenshot cells, `uefi-server-2g-plain-dhcp-screens`,
`bios-server-2g-plain-dhcp-screens` and, from D10.1, `uefi-desktop-8g-plain-dhcp-screens`,
run after the 30 in the nightly run (MX-16). Each boots the plain DHCP test image of its
edition with a second, empty disk (`--disks 2`), chooses the menu's
second entry, `screens`, the graphical installer with the skin, whose preseed leaves the
language with its location and the disk to ask, and presses keys after timed waits:
`down` and `ret` in GRUB's menu on UEFI, after saving the menu, which a test image also draws
on the screen with the theme; `entry1` at isolinux's `boot:` prompt on BIOS. It saves the
language, location, disk and progress screens and ends there; a person compares them with
the previous release's. Until D10.1 a partitioning screen came before the disk; the product
preseed now answers it (03-installer IN-08), so the disk follows the location.

The language cells, `uefi-server-2g-plain-dhcp-language` and
`uefi-desktop-8g-plain-dhcp-language`, install to the end from the entry `language screens`,
fifth in the test menu (MX-21). The graphical frontend asks the language and the country, the
cell presses `ret` on each, and the serial line then judges: a screen that takes no key leaves
the install unstarted, and the cell fails at its deadline.

The options cell, `uefi-server-8g-plain-dhcp-options`, runs last (MX-17). It installs the
ninth test image, whose preseed chooses every security option
(03-installer IN-14); the strict profile turns SSH off, so the cell reads the console alone:
stage 2 with the step `options`, then the doctor's lines, which the image's
`zethro-test-doctor.service` writes there, then the login prompt.

The desktop cells also see the greeter and the test user's session (IN-06 autologin) and
save both screens, then, after the doctor, the terminal, the file manager and the settings
in the dark theme and the settings again in the light one (04 LK-06). An encrypted image
installs with a passphrase generated per build, which the runner reads from
`<cache>/test-key-<edition>-<variant>/passphrase` (`--passphrase`) and types at each `unlock`
line; every cell prints the installer's question audit (03-installer IN-10) and the log
marks the seconds at which each console expectation was met (09-testing MX-06). A UEFI
cell resets the guest after its checks and expects it to boot again (MX-14). The runner
looks each second at the emulator's sockets and writes them to `<cell>.sockets.txt`; a
socket off loopback fails the cell (MX-02).

The cell disks live on `<cache>/run`,
which must be a tmpfs; mount it once, as root, for example with this line in `/etc/fstab`
(32 GiB holds the disks of four cells at once, 09-testing MX-07; the guests' memory comes
on top, and each cell's claim counts both):

```
tmpfs  /store/zethro/cache/run  tmpfs  size=32g,mode=0700,uid=zethro,gid=zethro  0  0
```

`-Drun=<dir>` names another tmpfs directory for one check. `zig build check` captures each
cell's report: a passed cell shows in the build summary only, a failed one prints its report
there; the logs are in `zig-out/test/` either way, `zig-out/matrix/` for the full matrix. A
fresh server cell may run 1500 s, a desktop, previous or update cell 2400 s (`--timeout`);
the runner verifies
the image against the `.sha256` file the builder writes beside it (`--sums`, SC-07). Without
`-Dcache` the quick matrix is reported as not run and `check` fails
(docs/PROCESS.md rule 11).
Each cell has 4 CPUs, and at most four cells run at once, each started when its memory
claim, its guest's memory, its edition's disk limit and 1024 MiB, fits in what the build's
other running cells leave of the machine's memory (09-testing MX-07). The desktop
test image installs with the static address 10.0.2.20/24 on QEMU's user network, whose DHCP
would give 10.0.2.15; the runner forwards the cell's SSH port to that address (`--guest`) and
the doctor reads it back from the netplan file and the interface (MX-08, 06 NP-03).
Every cell's network also forwards 10.0.2.100:80 to `repo-serve`, the runner's file server,
which QEMU starts for each connection (`guestfwd`, `--repo zig-out/test-repo --serve
zig-out/bin/repo-serve`, absolute paths): the test repository reaches the guest and nothing
else (MX-09).

## Expectation files

The format of the Zethro kernel project (kernel 04-build-test sec. 7.2), one directive per
line, `#` starts a comment:

| Directive | Meaning |
|---|---|
| `expect TEXT` | A line containing TEXT must appear after the line that met the previous `expect` |
| `end TEXT` | As `expect`; when met, the console phase ends and the emulator is stopped |
| `forbid TEXT` | No line may contain TEXT |
| `allow TEXT` | A line containing TEXT is exempt from every `forbid`, built-in ones included |
| `timeout N` | Seconds for the whole run, 1 to 3600; default 60 |
| `unlock TEXT` | As `expect`; when met, the runner types the cell's passphrase (`--passphrase FILE`) and a newline on the serial console; the passphrase is never logged |
| `answer TEXT => REPLY` | As `expect`; when met, the runner types REPLY and a newline on the serial console, an empty REPLY the installer's default; the reply is logged. A menu reaches the matcher as one line, so one `answer` stands for one screen (09-testing MX-20) |
| `ssh CHECK` | After `end`, any number of times: the runner connects over SSH and runs the fixed command of CHECK, `doctor` (`sudo -n /usr/sbin/zethro-setup && sudo -n /usr/sbin/zethro-doctor`, through the test sudoers entry), `stage` (`cat /etc/zethro/edition /etc/zethro/stage`), `setup` (the same, then `sudo -n /usr/sbin/zethro-setup`), `greeter` (waits up to 240 s for LightDM's greeter session, looking each second, then 5 s for it to draw) `session` (waits up to 30 s, LightDM's autologin delay, for the test user's graphical session, looking each second, then 60 s idle), `terminal`, `files`, `settings` (each closes the others, starts that application in the session, waits up to 20 s for it and 3 s for its window; `terminal` first prints the GTK theme in use), `light` (sets the light variant, `Zethro-Light`, and prints the theme in use) `lynis` (runs `lynis audit system --quick` through the test entry and judges its screen in the guest: prints `lynis: index N` and each warning not in `tests/lynis-accepted.list`; exit 1 below 80 or on such a warning, 09-testing MX-04) `update` and `undo` (`zethro-update` and `zethro-update --undo` through the test entry, 09-testing MX-10), `versions` (each installed `zethro-*` package with its version and `installed`, then `release` and the release file), `repo` (`apt-get update` of the `zethro` source alone through the test entry, then `apt-cache policy zethro-keyring`, 09-testing MX-09) or `locked` (prints the test user's binding of Super+L, then waits up to 60 s for LightDM's greeter beside the test user's session on seat0, then 5 s for it to draw; the cell presses the key with `sendkey` first); the `expect` lines that follow match its output, and its exit status must be 0, except 2 of `doctor` and 1 of `update`, which the `expect` lines judge |
| `sendkey KEYS` | After `end`, between SSH phases: the keys pressed together over QMP (`send-key`), one to three QEMU key names of `a-z`, `0-9`, `_`, joined by `-` |
| `screendump NAME` | After `end`, between SSH phases: the screen saved over QMP as `<cell>-NAME.png`; NAME is 1 to 32 of `a-z`, `0-9`, `-` |
| `sleep N` | After `end`, between phases: waits N seconds, 1 to 600, for a screen that writes nothing to the serial line (09-testing MX-16) |
| `include NAME` | The lines of `parts/NAME.part`, beside the file, in its place; NAME is 1 to 32 of `a-z`, `0-9`, `-`; a part includes nothing |
| `reboot` | After `end`, at most once: the guest reset over QMP (`system_reset`), then a second console phase with the `expect`, `unlock`, `allow` and `end` lines that follow; `allow` lines hold for their boot, `forbid` lines for the whole run (09-testing MX-14) |

| Rule | Detail |
|---|---|
| Matching | Plain substring, case sensitive; no patterns |
| Lines | Split at LF; CR dropped; every byte outside 0x20 to 0x7E shown as `\xNN` before matching and in reports (SC-04); a line not yet ended that holds the awaited text is taken as a line, for prompts such as `login: ` |
| Built-in forbids | `error:`, `failed`, `Traceback`, `segfault`, `apparmor="DENIED"` (09-testing sec. 3) |
| Limits | File 64 KiB, 256 directives, TEXT 200 bytes, line 1024 bytes, log 64 MiB |
| Differences from the kernel format | Timeout ceiling 3600 s instead of 600 s, for unattended installs; `ssh` added; `cmdline`, `loader`, `machine`, `display` not used; `screendump` writes PNG |

## Runner

| Item | Detail |
|---|---|
| Emulator | `qemu-system-x86_64 -machine q35`; KVM with `-cpu host` when the user may open `/dev/kvm`, otherwise TCG with `-cpu max` |
| Firmware | UEFI: `OVMF_CODE_4M.secboot.fd` with a private copy of `OVMF_VARS_4M.ms.fd` per run (Secure Boot on, Microsoft keys enrolled); BIOS: SeaBIOS |
| Disk | With `--disks 2`, a second empty qcow2 beside the first, never booted (MX-16). A fresh qcow2 per run, made by `qemu-img` in `<run>/<cell>/` (`--run`, an absolute path on a tmpfs, checked in `/proc/self/mountinfo`), opened `cache=unsafe,aio=io_uring,discard=unmap,detect-zeroes=unmap` on virtio-blk and removed with its directory when the run ends (09-testing MX-03); it boots before the CD, so an install reboots into the installed system |
| Console | `-serial stdio`: a pipe the runner reads line by line until the console phase ends, then copies to `<cell>.raw` until the emulator ends |
| Network | None, or QEMU's user network with `restrict=on` and SSH forwarded from a loopback port when the cell has the SSH options: the guest reaches nothing outside the host and gets no name server (IN-07) |
| Output | `zig-out/test/<cell>.log` (escaped console, then the SSH output; written while the cell runs), `<cell>.raw`, `<cell>.qemu.txt` (the emulator's standard error), `<cell>-NAME.png` |
| QMP | `-qmp unix:<out>/<cell>.qmp,server=on,wait=off`; the runner sends `qmp_capabilities`, then `screendump` with the PNG format |
| Process | QEMU runs as `setpriv --pdeathsig KILL -- qemu-system-x86_64 ...` in its own process group: it dies with the runner. On SIGINT, SIGTERM or SIGHUP the runner kills the group, removes the disk and the cell's directory on the run tmpfs, then ends by the same signal; on every other way out it does the same before it returns |
| Exit status | 0 passed, 1 failed, 2 could not run; never reported as passed when not run |
| Report | One line when passed; on failure the reason, the first unmet directive and the last 40 lines |

The keep cells, `uefi-server-2g-encrypted-dhcp-keep` and `uefi-server-2g-plain-dhcp-keep`, are
in the quick matrix (the encrypted one) and in the nightly run, the hand cell,
`uefi-server-2g-encrypted-dhcp-hand`, and from H-43 the back cell,
`uefi-server-2g-encrypted-dhcp-back`, in the nightly run (MX-20). The back cell partitions
without an EFI system partition, sees GRUB fail, partitions again and finishes. Each makes its
first disk before the install (`--keep yes`, `--disk 40`): a recovery partition, an EFI system
partition, an NTFS-typed partition, a gap, a second recovery partition. It installs the
variant's test image through the custom partitioning test entry, driving the partitioner: the
keep cells its guided choice, the hand cell `Manual`, `Go Back`, then every partition by hand.
It then checks on the host that the four are as they were, content and table entries, and the
new partitions sit in the gap; the tables and the entries before and after are in
`zig-out/matrix/<cell>.layout.txt`. The build host needs `mkfs.vfat` (dosfstools) and
`qemu-img`.
