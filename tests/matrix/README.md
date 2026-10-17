# QEMU matrix

The cells of 09-testing sec. 2, one expectation file each, run by `tools/matrix.zig`.

## Running

| Command | Does |
|---|---|
| `zig build check -Dfixture=<image>` | Lint, unit tests and the quick matrix |
| `zig-out/bin/matrix --cell ... ` | One cell by hand; the options are those `build.zig` passes |

Until D01.2 builds Zethro images, the quick matrix is the one cell `stock-uefi`: it boots a
stock Debian image under UEFI with Secure Boot and matches the firmware's hand-over to the
image's boot loader. The image is the fixture `debian-13.0.0-amd64-DVD-1.iso`, SHA-256
`c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92`, checked by the runner
before it boots (SC-07). Fixtures are kept outside the repository and never committed.
Without `-Dfixture` the quick matrix is reported as not run and `check` fails (AGENTS.md
rule 11).

BIOS cells enter in D01.2 (09-testing sec. 2, known gap).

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
| `doctor` | After `end`: the runner connects over SSH and runs `zethro-doctor`; the `expect` lines that follow match its output, and its exit status must be 0 |

| Rule | Detail |
|---|---|
| Matching | Plain substring, case sensitive; no patterns |
| Lines | Split at LF; CR dropped; every byte outside 0x20 to 0x7E shown as `\xNN` before matching and in reports (SC-04) |
| Built-in forbids | `error:`, `failed`, `Traceback`, `segfault`, `apparmor="DENIED"` (09-testing sec. 3) |
| Limits | File 64 KiB, 256 directives, TEXT 200 bytes, line 1024 bytes, log 64 MiB |
| Differences from the kernel format | Timeout ceiling 3600 s instead of 600 s, for unattended installs; `doctor` added; `cmdline`, `loader`, `machine`, `display`, `screendump` not used |

## Runner

| Item | Detail |
|---|---|
| Emulator | `qemu-system-x86_64 -machine q35`, KVM when the user may open `/dev/kvm`, otherwise TCG |
| Firmware | UEFI: `OVMF_CODE_4M.secboot.fd` with a private copy of `OVMF_VARS_4M.ms.fd` per run (Secure Boot on, Microsoft keys enrolled); BIOS: SeaBIOS |
| Disk | A fresh qcow2 per run, made by `qemu-img` |
| Network | None, or user networking with SSH forwarded from a loopback port when the cell has the SSH options |
| Output | `zig-out/test/<cell>.log` (escaped console, then doctor output), `<cell>.raw`, `<cell>.qemu.txt` |
| Exit status | 0 passed, 1 failed, 2 could not run; never reported as passed when not run |
| Report | One line when passed; on failure the reason, the first unmet directive and the last 40 lines |
