# QEMU matrix

The cells of 09-testing sec. 2, one expectation file each, run by `tools/matrix.zig`.

## Running

| Command | Does |
|---|---|
| `zig build check -Dcache=<dir> [-Dbase=<base image>]` | Lint, unit tests, the server and desktop test images and the quick matrix |
| `zig-out/bin/matrix --cell ... ` | One cell by hand, after `zig build`, which installs the current runner; the options are those `build.zig` passes. V, D03.1: a runner left in `zig-out/bin` from before D02.1 lacks `restrict=on`, and its cell reaches the network |

The quick matrix (09-testing sec. 2, from D03.1) is two cells, one on each test image
(03-installer IN-06), each installing unattended on the serial console, rebooting into
the installed system, running stage 2 on its first boot from the image's pool (IN-07), and
over SSH running stage 2 again, which must change nothing, and the doctor, which must pass:

| Cell | Firmware | CPUs, memory | Disk, network |
|---|---|---|---|
| `uefi-server-encrypted-fresh` | UEFI, Secure Boot on | 4, 2 GiB | 16 GiB encrypted, DHCP |
| `uefi-server-encrypted-update` | UEFI, Secure Boot on | 4, 2 GiB | 16 GiB encrypted, DHCP; then `zethro-update` to `<version>+t1` and its undo (MX-10) |
| `bios-desktop-static-fresh` | BIOS | 4, 8 GiB | 16 GiB plain, static 10.0.2.20/24 |

The desktop cell also sees the greeter and the test user's session (IN-06 autologin) and
saves both screens, then, after the doctor, the terminal, the file manager and the settings
in the dark theme and the settings again in the light one (04 LK-06).
`bios-server-encrypted-fresh.expect` stays for the full matrix (D08.1). From D06.1 the server
test image installs encrypted with a passphrase generated per build, which the runner reads
from `<cache>/test-key-server/passphrase` (`--passphrase`) and types at each `unlock` line;
every cell prints the installer's question audit (03-installer IN-10) and the log marks
the seconds at which each console expectation was met (09-testing MX-06).

Both test images build at once, and each cell starts when its image is ready, so the two
cells run side by side (09-testing sec. 3, speed). The cell disks live on `<cache>/run`,
which must be a tmpfs; mount it once, as root, for example with this line in `/etc/fstab`
(16 GiB holds both cells' disks; the guests' memory comes on top):

```
tmpfs  /store/zethro/cache/run  tmpfs  size=16g,mode=0700,uid=zethro,gid=zethro  0  0
```

`-Drun=<dir>` names another tmpfs directory for one check. `zig build check` captures each
cell's report: a passed cell shows in the build summary only, a failed one prints its report
there; the logs are in `zig-out/test/` either way. The server cell may run 900 s,
the desktop cell 1800 s (`--timeout`); the runner verifies
the image against the `.sha256` file the builder writes beside it (`--sums`, SC-07). Without
`-Dcache` the quick matrix is reported as not run and `check` fails
(docs/PROCESS.md rule 11).
Each cell has 4 CPUs, and at most three cells run at once (09-testing MX-07). The desktop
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
| `ssh CHECK` | After `end`, any number of times: the runner connects over SSH and runs the fixed command of CHECK, `doctor` (`sudo -n /usr/sbin/zethro-setup && sudo -n /usr/sbin/zethro-doctor`, through the test sudoers entry), `stage` (`cat /etc/zethro/edition /etc/zethro/stage`), `setup` (the same, then `sudo -n /usr/sbin/zethro-setup`), `greeter` (waits up to 240 s for LightDM's greeter session, looking each second, then 5 s for it to draw) `session` (waits up to 30 s, LightDM's autologin delay, for the test user's graphical session, looking each second, then 60 s idle), `terminal`, `files`, `settings` (each closes the others, starts that application in the session, waits up to 20 s for it and 3 s for its window; `terminal` first prints the GTK theme in use), `light` (sets the light variant, `Zethro-Light`, and prints the theme in use) `lynis` (runs `lynis audit system --quick` through the test entry and judges its screen in the guest: prints `lynis: index N` and each warning not in `tests/lynis-accepted.list`; exit 1 below 80 or on such a warning, 09-testing MX-04) `update` and `undo` (`zethro-update` and `zethro-update --undo` through the test entry, 09-testing MX-10), `versions` (each installed `zethro-*` package with its version and `installed`, then `release` and the release file), `repo` (`apt-get update` of the `zethro` source alone through the test entry, then `apt-cache policy zethro-keyring`, 09-testing MX-09) or `locked` (prints the test user's binding of Super+L, then waits up to 60 s for LightDM's greeter beside the test user's session on seat0, then 5 s for it to draw; the cell presses the key with `sendkey` first); the `expect` lines that follow match its output, and its exit status must be 0 |
| `sendkey KEYS` | After `end`, between SSH phases: the keys pressed together over QMP (`send-key`), one to three QEMU key names of `a-z`, `0-9`, `_`, joined by `-` |
| `screendump NAME` | After `end`, between SSH phases: the screen saved over QMP as `<cell>-NAME.png`; NAME is 1 to 32 of `a-z`, `0-9`, `-` |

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
| Disk | A fresh qcow2 per run, made by `qemu-img` in `<run>/<cell>/` (`--run`, an absolute path on a tmpfs, checked in `/proc/self/mountinfo`), opened `cache=unsafe,aio=io_uring,discard=unmap,detect-zeroes=unmap` on virtio-blk and removed with its directory when the run ends (09-testing MX-03); it boots before the CD, so an install reboots into the installed system |
| Console | `-serial stdio`: a pipe the runner reads line by line until the console phase ends, then copies to `<cell>.raw` until the emulator ends |
| Network | None, or QEMU's user network with `restrict=on` and SSH forwarded from a loopback port when the cell has the SSH options: the guest reaches nothing outside the host and gets no name server (IN-07) |
| Output | `zig-out/test/<cell>.log` (escaped console, then the SSH output; written while the cell runs), `<cell>.raw`, `<cell>.qemu.txt` (the emulator's standard error), `<cell>-NAME.png` |
| QMP | `-qmp unix:<out>/<cell>.qmp,server=on,wait=off`; the runner sends `qmp_capabilities`, then `screendump` with the PNG format |
| Process | QEMU runs as `setpriv --pdeathsig KILL -- qemu-system-x86_64 ...` in its own process group: it dies with the runner. On SIGINT, SIGTERM or SIGHUP the runner kills the group, removes the disk and the cell's directory on the run tmpfs, then ends by the same signal; on every other way out it does the same before it returns |
| Exit status | 0 passed, 1 failed, 2 could not run; never reported as passed when not run |
| Report | One line when passed; on failure the reason, the first unmet directive and the last 40 lines |
