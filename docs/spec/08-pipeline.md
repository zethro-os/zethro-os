# 08 Pipeline, packages, updates, website

Specification chapter 8. Revision 8, 2026-10-23. Depends on: 01-overview, 02-base, 03-installer.

`zig build` drives everything (D-08, D-09). The build machine is Debian 13 with Zig 0.17.0,
QEMU (`qemu-system-x86`, `qemu-utils`, `ovmf`) and the Debian tools the builder calls:
`xorriso`, `debconf` (`debconf-set-selections`), `openssh-client` (`ssh-keygen`), `curl`
and `dpkg` (`dpkg-deb`). The image keeps the base image's boot records (PB-02), so no
boot loader or file system tool is called.

## 1. Commands

| Command | Does |
|---|---|
| `zig build image -Dedition=desktop` | The installer image (03-installer sec. 1) for one edition; both without the option |
| `zig build tools` | The Zethro tools as static Zig binaries |
| `zig build pkg` | The packages of R-PIPE-04 with `dpkg-deb`, from `pkg/`; `zethro-setup` from D02.1 |
| `zig build repo` | The `zethro` apt repository: pool, `Packages`, `Release`, signed `InRelease` |
| `zig build test` | Unit tests of the tools and the configuration validators |
| `zig build lint` | Lint of scripts, configuration and documents, and `zig fmt --check`; the part of `check` that GitHub Actions runs (added in D01.1) |
| `zig build check` | Lint of scripts and configuration, unit tests, preseed validation, the quick QEMU matrix |
| `zig build matrix` | The full QEMU matrix (09-testing) |
| `zig build site` | The website into `zig-out/site` |
| `zig build release` | `image`, `pkg`, `repo`, `matrix`, checksums, signatures, `site`; refuses if any step failed |

The live image and Calamares (R-INST-06, release 2.0; L-02) have no pipeline step before 2.0.

## 2. Image build

| Step | Action | Rule |
|---|---|---|
| 1 | Fetch Debian's netinst image for the pinned point release and verify its signature and checksum | PB-01 |
| 2 | Fetch the packages of the local pool (Zethro packages and what stage 2 needs offline, 03-installer IN-07) once from `deb.debian.org`, each pinned by version and SHA-256 in `conf/packages/pool.lock`, with `curl` restricted to HTTPS; a cached file is used when its checksum matches the lock | PB-01 |
| 3 | Unpack the image tree; add the preseed, the pool, the key, the boot menu and theme; from D06.1 the installer's templates and scripts (03-installer IN-08, IN-09), the tool `zethro-di` (IN-11), the second initrd packed from the installer skin and the boot menu skins (IN-12, 04-desktop BT-01) | - |
| 4 | Rebuild the ISO (xorriso) with the same UEFI and BIOS boot layout as Debian's | PB-02 |
| 5 | Boot the result in QEMU, UEFI and BIOS, install unattended, verify the system boots and the doctor passes | PB-03 |
| 6 | Write `SHA256SUMS` and sign it; name the image `zethro-os-<version>-<edition>-amd64.iso`; `<version>` is the version in `build.zig.zon`; a release tag equals it | PB-04 |

| # | Rule |
|---|---|
| PB-01 | Every input is pinned: Debian point release, snapshot date, package versions, upstream archive checksums. Two builds from the same commit produce identical images (R-PIPE-02); timestamps and identifiers in the image come from the commit date. |
| PB-02 | The image boots on UEFI (with Secure Boot, since Debian's signed components are reused unchanged) and BIOS. |
| PB-03 | No image is published that did not install and verify itself in the emulator. |
| PB-04 | Signing uses a key kept on the build machine, never in the repository; `zig build release` fails without it. |

## 3. Packages and repository

| Package | Content |
|---|---|
| `zethro-setup` | The tool, its steps, the managed configuration templates, the systemd first-boot unit |
| `zethro-doctor` | The checker |
| `zethro-update` | The updater |
| `zethro-theme` | GTK overrides, icon overrides, wallpapers, terminal scheme, Plymouth, GRUB and LightDM themes, fonts configuration |
| `zethro-examples` | The example programs and the guides as manual pages |

| # | Rule |
|---|---|
| RP-01 | Packages are built by `dpkg-deb` from `pkg/<name>/` with a `DEBIAN/control` that pins the Zethro version. |
| RP-02 | The repository is one suite `zethro` with components `main`; its `InRelease` is signed; the public key ships in the image and in the `zethro-keyring` package; apt verifies before install (R-SEC-08). |
| RP-03 | A release is a tag; the repository holds every release's packages so an old system can update step by step. |

## 4. `zethro-update`

| Step | Action |
|---|---|
| 1 | Reads the current release from `/etc/zethro/release`; fetches the repository index; tells what will change (packages, upstream extras, settings) |
| 2 | `apt full-upgrade` of the Zethro packages and Debian updates; purges packages dropped from the list (PK-04) |
| 3 | Upstream extras by checksum, switching links (UP-03) |
| 4 | Re-runs `zethro-setup` (idempotent) so new managed settings apply; local overrides untouched |
| 5 | Runs the doctor; writes the new release; prints the changelog entry |

Undo (R-PIPE-05): the previous Zethro package versions and upstream versions stay available;
`zethro-update --undo` reinstalls them and re-runs setup. Debian packages are not rolled back.

## 5. Website

Static, generated by `zig build site` from the repository (R-PIPE-07): home with one
screenshot and one download button per edition; downloads with checksums and signatures;
install guide; user and administrator guides; changelog from the tags; screenshots from the
matrix. The design uses the tokens of 04-desktop sec. 2. No script, no tracking, a
Content-Security-Policy on every page. Hosted as static files on GitHub Pages from 1.0;
there is no other host (D-12).

## 6. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version |
| 2 | 2026-10-18 | `zig build lint` (D01.1) |
| 3 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). |
| 4 | 2026-10-18 | Owner answers to review round 1 (`evidence/docs-review-1.md` sec. 4). `<version>` |
| 5 | 2026-10-18 | Pool of IN-07, by decision of the project owner (D02.1); image build step 2 |
| 6 | 2026-10-18 | `curl` for the pool; `zig build pkg` builds `zethro-setup` (D02.1) |
| 7 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). Build machine tools; pkg names R-PIPE-04; RP-01 clause removed; website hosting; no live image step before 2.0 |
| 8 | 2026-10-23 | Step 3: the installer's questions, `zethro-di`, the skin initrd (D06.1) |
