# Building Zethro OS

Revision 18, 2026-10-30. How to build and test this repository on the build machine
(08-pipeline sec. 1). `zig build` is the only entry point (STANDARD LG-04).

## 1. Build machine

Debian 13 amd64 with the packages below and Zig 0.17.0 (STANDARD LG-01). Versions are those
of the build machine on the date of this document (V, `dpkg -l`).

| Need | Debian package | Used by |
|---|---|---|
| Emulator | `qemu-system-x86` (1:10.0.13+ds-0+deb13u1) | `tools/matrix.zig` |
| Disk images | `qemu-utils` (same version) | `tools/runner.zig`, `qemu-img create` |
| UEFI firmware with Secure Boot | `ovmf` (2025.02-8+deb13u1) | `OVMF_CODE_4M.secboot.fd`, `OVMF_VARS_4M.ms.fd` |
| SSH into the guest | `openssh-client` | Doctor phase of a cell |
| SVG to PNG | `librsvg2-2` (2.60.0+dfsg-1+deb13u1), `libcairo2` (1.18.4-1+b1), loaded at run time | `tools/theme.zig` (04 TH-02) |
| Parent-death signal for QEMU | `util-linux` (`setpriv`, 2.41.5-0+deb13u1) | `tools/runner.zig`: QEMU never outlives the runner (09-testing sec. 3) |
| Shell script check | `shellcheck` (0.10.0-1), optional | `tools/lint.zig` (LG-02); without it, scripts are reported as not run |
| Signature checks by hand | `gpgv`, `debian-keyring` | Verifying a stock image (evidence of D01.1) |
| Image tree | `xorriso` | `tools/image.zig`: pool listing and the image rebuild |
| Preseed validation | `debconf` (`debconf-set-selections`) | IN-04 |
| Test key | `openssh-client` (`ssh-keygen`) | IN-06 |
| Pool fetch, once | `curl` | `tools/image_pool.zig`, a locked file missing from the cache (IN-07) |
| Debian packages | `dpkg` (`dpkg-deb`) | `tools/pkg.zig`, `zethro-setup` (RP-01) |
| Repository signing | `gnupg` (`gpg`, `gpgconf`) | `tools/repo.zig`: the test key, `InRelease` (PB-04, RP-05) |
| apt verification | `apt` (`apt-get`, `sqv`) | `repo verify`, in `check` (RP-06) |
| Commit date | `git` | `SOURCE_DATE_EPOCH` of packages and images (PB-01) |

Zig 0.17.0 is installed from the official archive, verified before unpacking (SC-07):

| Item | Value |
|---|---|
| Archive | `https://ziglang.org/download/0.17.0/zig-x86_64-linux-0.17.0.tar.xz` |
| SHA-256 | `1cbe9df9f27e6b78d14ccbca43b6703a404ef79ef1c463de901d7f088d4e2026` (V, ziglang.org download index, 2026-10-18) |
| Place | `/opt/zig-0.17.0`, link `/opt/zig`, `zig` on the path |

`build.zig` refuses any other Zig version at compile time.

KVM is used when the user may open `/dev/kvm` (group `kvm`), with `-cpu host`; otherwise QEMU
runs TCG, which is slower but gives the same verdicts. The cells' disks need a tmpfs at
`<cache>/run`, mounted once by root (`tests/matrix/README.md`; 09-testing MX-03), or another
tmpfs directory given with `-Drun`.

## 2. Commands

| Command | Does | State |
|---|---|---|
| `zig build` | Builds the tools `lint`, `matrix`, `image`, `pkg`, `repo`, `zethro-setup` and `zethro-doctor` into `zig-out/bin` | Works |
| `zig build tools` | `zethro-setup`, `zethro-doctor`, `zethro-update` and `zethro-di` | Works |
| `zig build theme` | The theme tree of 04 TH-01 under `zig-out/theme/` | Works |
| `zig build pkg` | `zig-out/pkg/zethro-setup_<version>_amd64.deb`, `zethro-doctor_<version>_amd64.deb` and `zethro-theme_<version>_all.deb` | Works |
| `zig build test` | Unit tests of every file under `tools/` | Works |
| `zig build lint` | Lint of the whole tree and `zig fmt --check` | Works |
| `zig build image -Dcache=<dir> -Drelease-key=<file> [-Dbase=<base image>] [-Dedition=server] [-Dtest=true]` | The installer image of one edition, both without `-Dedition`; with `-Dtest` also the test image (IN-06). A product image carries the keyring of `-Drelease-key`, the public half of the release key, and fails without it or with a key other than the pin of `conf/repo.zon` (08-pipeline PB-04) | Works |
| `zig build check -Dcache=<dir> [-Dbase=<base image>] [-Drun=<tmpfs dir>]` | `lint`, `test`, the per-build test key in `<cache>/test-signing-key`, the test repository `zig-out/test-repo` and its apt check (RP-06), the test images of the quick cells and the quick matrix, each step as soon as its inputs exist | Works; without `-Dcache` it fails as not run |
| `zig build repo -Drelease-key=<file>` | The `zethro` repository in `zig-out/repo` with the release key's keyring, without `InRelease`, which the project owner signs at the release (RP-05) | Works; fails without the key |
| `zig build matrix -Dcache=<dir> [-Dbase=<base image>] [-Drun=<tmpfs dir>]` | The full matrix of 09-testing sec. 2: the nine test images (MX-13), the previous release `conf/matrix.zon` built from its tag into `<cache>/previous` and `zig-out/previous-repo` (MX-12), the 30 cells, the three screenshot cells of MX-16 and the options cell of MX-17 at most four at a time, each started when its memory claim fits (MX-07), into `zig-out/matrix/`, then `zig-out/matrix/report.md` (MX-15); the nightly units are in `conf/host/` (docs/guides/admin.md) | Works; fails when a cell failed, and without `-Dcache` as not run |
| `zig build matrix-list` | The full matrix's cells, one per line (MX-01) | Works |
| `zig build site [-Dsums=<SHA256SUMS>]` | The website in `zig-out/site/` from the repository alone, every page checked (08-pipeline WS-01 to WS-08); with `-Dsums` the download page lists the images' checksums | Works |
| `zig build point-release -Dcache=<dir> [-Dcommit=true [-Dpush=true]]` | Debian's current netinst against the pin; a newer point release pinned again in `conf/base.zon`, `conf/packages/pool.lock` and the patch number of `build.zig.zon`, committed on `dev/point-<major>.<minor>` with `-Dcommit`, pushed with `-Dpush` (08-pipeline RL-01 to RL-03) | Works; `point-release: <netinst> is current` when nothing is new |
| `zig build release -Dcache=<dir> -Drelease-key=<file> -Dhandover=<dir>` | At the tag `v<version>` of a clean tree: the product images, `zig-out/repo`, the full matrix, then `zig-out/release/` with the document root `repo/`, the images, `SHA256SUMS` and the key's public half below `repo/images/<version>/` and the site `site/`, unsigned; then the signing request in `<handover>/<version>/` (RL-04 to RL-06, RL-11) | Works; refuses off the tag, with changes, without the key or with another |
| `zig build release-adopt -Dsigned=<dir>` | The project owner's `InRelease` and `SHA256SUMS.sig` checked against the staged release and the pinned key, then put in place with `MANIFEST` (RL-12) | Works; refuses any other file, signature or key and changes nothing |
| `zig build publish -Dpublish=<dir>` | The staged release into the document root `<dir>`, the indexes last (RL-07) | Works; refuses to change a published file |
| `zig build release-verify -Durl=<address>` | The published release as a user sees it: signature, images, repository, the site's links (RL-08) | Works |

The binaries that ship target x86-64-v2, the build-machine tools x86-64-v3; all are built
ReleaseSafe (LG-01, STYLE A7).

## 3. The base image

From D07.1 the base image is `debian-13.7.0-amd64-netinst.iso`, pinned with its SHA-256 in
`conf/base.zon` (03-installer sec. 1). `zig build` fetches it once into
`<cache>/fetch/netinst-13.7.0/` from `cdimage.debian.org`, following its redirect to a
Debian mirror, and checks `SHA256SUMS.sign` against Debian's CD signing key of
`debian-role-keys` (package `debian-keyring`), then the image against the signed
`SHA256SUMS` and the pin (08-pipeline PB-05); `-Dbase` names another copy of the same file.
The builder checks the SHA-256 again before it reads the image and stops on a mismatch. The
other downloads are the pool of 03-installer IN-07, the packages of
`conf/packages/pool.lock`, fetched once into `<cache>/archive/pool`, and the archives of
`conf/upstream.zon` (02-base UP-04), fetched once into `<cache>/archive/upstream`; each is
taken from there whenever its SHA-256 matches. Every download is a line of
`<cache>/fetch/fetch.log`. A cell never downloads. Images, their `.sha256` files, stage
trees and the test keys are written under `-Dcache`, outside the repository.

## 4. Output

| Path | Content |
|---|---|
| `zig-out/bin/` | `lint`, `matrix`, `image`, `pkg`, `repo`, `previous`, `repo-serve`, `site`, `release`, `zethro-setup`, `zethro-doctor` |
| `zig-out/pkg/` | The Zethro packages and their trees |
| `<cache>/archive/pool/`, `<cache>/archive/upstream/` | The locked packages of IN-07; the upstream archives of UP-04 |
| `<cache>/zethro-os-<version>-<edition>-amd64[-test-<variant>].iso` and `.sha256` | Installer images (PB-04); a test image by variant, `<encrypted or plain>-<dhcp or static>` (MX-13) |
| `<cache>/stage-<edition>-<variant or product>/`, `<cache>/test-key-<edition>-<variant>/` | Stage trees; the test key pair and passphrase of each test image (IN-06) |
| `zig-out/test/<cell>.log` | Escaped console of a cell, then the SSH output |
| `zig-out/test/<cell>.raw`, `.qemu.txt`, `.sockets.txt` | Raw serial bytes; the emulator's own messages; its sockets (MX-02) |
| `zig-out/matrix/` | The full matrix's cells as `zig-out/test/` holds the quick ones, each `<cell>.result`, and `report.md` (MX-15) |
| `<cache>/previous/` | The previous release built from its tag: its tree in `src/`, its images, its packages in `debs/` (MX-12) |
| `<cache>/run/<cell>/disk.qcow2` | The cell's disk, on a tmpfs, removed when the run ends (MX-03) |
| `zig-out/test/<cell>.vars.fd` | The cell's private firmware variables |
| `zig-out/release/` | The staged release: `repo/`, `site/`, and after `release-adopt` the two signatures and `MANIFEST` (08-pipeline RL-05, RL-12) |
| `<cache>/point/` | The point release's work: Debian's current sums, the private apt state of RL-02 |

`zig-out/` and `.zig-cache/` are build output and are never committed.
