# Building Zethro OS

Revision 1, 2026-10-18. How to build and test this repository on the build machine
(08-pipeline sec. 1). `zig build` is the only entry point (HACKING LG-04).

## 1. Build machine

Debian 13 amd64 with the packages below and Zig 0.17.0 (HACKING LG-01). Versions are those
of the build machine on the date of this document (V, `dpkg -l`).

| Need | Debian package | Used by |
|---|---|---|
| Emulator | `qemu-system-x86` (1:10.0.13+ds-0+deb13u1) | `tools/matrix.zig` |
| Disk images | `qemu-utils` (same version) | `tools/runner.zig`, `qemu-img create` |
| UEFI firmware with Secure Boot | `ovmf` (2025.02-8+deb13u1) | `OVMF_CODE_4M.secboot.fd`, `OVMF_VARS_4M.ms.fd` |
| SSH into the guest | `openssh-client` | Doctor phase of a cell |
| Shell script check | `shellcheck` (0.10.0-1), optional | `tools/lint.zig` (LG-02); without it, scripts are reported as not run |
| Signature checks by hand | `gpgv`, `debian-keyring` | Verifying a stock image (evidence of D01.1) |

Zig 0.17.0 is installed from the official archive, verified before unpacking (SC-07):

| Item | Value |
|---|---|
| Archive | `https://ziglang.org/download/0.17.0/zig-x86_64-linux-0.17.0.tar.xz` |
| SHA-256 | `1cbe9df9f27e6b78d14ccbca43b6703a404ef79ef1c463de901d7f088d4e2026` (V, ziglang.org download index, 2026-10-18) |
| Place | `/opt/zig-0.17.0`, link `/opt/zig`, `zig` on the path |

`build.zig` refuses any other Zig version at compile time.

KVM is used when the user may open `/dev/kvm` (group `kvm`); otherwise QEMU falls back to
TCG, which is slower but gives the same verdicts.

## 2. Commands

| Command | Does | State |
|---|---|---|
| `zig build` | Builds the tools `lint` and `matrix` into `zig-out/bin` | Works |
| `zig build test` | Unit tests of every file under `tools/` | Works |
| `zig build lint` | Lint of the whole tree and `zig fmt --check` | Works |
| `zig build check -Dfixture=<image>` | `lint`, `test` and the quick matrix | Works; without `-Dfixture` it fails as not run |
| `zig build image`, `tools`, `pkg`, `repo`, `matrix`, `site`, `release` | 08-pipeline sec. 1 | Fail, naming the increment that brings them |

Binaries target x86-64-v3 and are built ReleaseSafe (LG-01, STYLE A7).

## 3. The quick matrix fixture

Until D01.2 builds Zethro images, the quick matrix boots a stock Debian image: the fixture
`debian-13.0.0-amd64-DVD-1.iso`, SHA-256
`c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92`, as published in
Debian's signed `SHA256SUMS` for 13.0.0. Fixtures are kept outside the repository; give the
path with `-Dfixture`. The runner checks the SHA-256 before it boots the image and refuses a
mismatch (exit status 2).

## 4. Output

| Path | Content |
|---|---|
| `zig-out/bin/` | `lint`, `matrix` |
| `zig-out/test/<cell>.log` | Escaped console of a cell, then the doctor output |
| `zig-out/test/<cell>.raw`, `.qemu.txt` | Raw serial bytes; the emulator's own messages |
| `zig-out/test/<cell>.qcow2`, `.vars.fd` | The cell's private disk and firmware variables |

`zig-out/` and `.zig-cache/` are build output and are never committed.
