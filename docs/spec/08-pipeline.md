# 08 Pipeline, packages, updates, website

Specification chapter 8. Revision 14, 2026-10-29. Depends on: 01-overview, 02-base, 03-installer.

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
| `zig build repo` | The `zethro` apt repository: pool, `Packages`, `Release`, signed `InRelease` (RP-05); only with `-Dsigning-key` (PB-04) |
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
| 1 | Fetch Debian's netinst image for the pinned point release and verify its signature and checksum | PB-01, PB-05 |
| 2 | Fetch the packages of the image's pool (what stage 1 installs beyond the netinst, 03-installer IN-07) once from `deb.debian.org`, each pinned by version and SHA-256 in `conf/packages/pool.lock`, with `curl` restricted to HTTPS; a cached file is used when its checksum matches the lock | PB-01 |
| 3 | Unpack the image tree; add the pool to the image's package repository with its indexes (IN-07), the preseed, the Zethro packages, the key, the boot menu and theme; from D06.1 the installer's templates and scripts (03-installer IN-08, IN-09), the tool `zethro-di` (IN-11), the second initrd packed from the installer skin and the boot menu skins (IN-12, 04-desktop BT-01) | - |
| 4 | Rebuild the ISO (xorriso) with the same UEFI and BIOS boot layout as Debian's | PB-02 |
| 5 | Boot the result in QEMU, UEFI and BIOS, install unattended, verify the system boots and the doctor passes | PB-03 |
| 6 | Write `SHA256SUMS` and sign it; name the image `zethro-os-<version>-<edition>-amd64.iso`; `<version>` is the version in `build.zig.zon`; a release tag equals it | PB-04 |

| # | Rule |
|---|---|
| PB-01 | Every input is pinned: Debian point release, snapshot date, package versions, upstream archive checksums. Two builds from the same commit produce identical images (R-PIPE-02); timestamps and identifiers in the image come from the commit date. From D07.1 the commit date of `HEAD` is the `SOURCE_DATE_EPOCH` of every step: the file times in the packages, the cpio of the skin and the ISO's dates and volume identifiers; the repository's `Release` takes it as its `Date`. Each tool reads it when it runs, `git log -1 --format=%ct` in the repository, never the build's configuration, so a step that needs no date runs without git (lint and unit tests in GitHub Actions); without git, or outside a repository, `SOURCE_DATE_EPOCH` given to the build stands for it. An image is not built without either; a package or the repository is, with the current time. `InRelease` is signed at build time and is in no image. |
| PB-02 | The image boots on UEFI (with Secure Boot, since Debian's signed components are reused unchanged) and BIOS. |
| PB-03 | No image is published that did not install and verify itself in the emulator. |
| PB-04 | Signing uses a key kept on the build machine, never in the repository; `zig build release` fails without it. From D07.1 the key is a GnuPG home directory holding one secret signing key, given as `-Dsigning-key=<dir>`; `zig build repo`, a product image (its `zethro-keyring`) and `release` fail without it. The matrix signs with a test key generated per build in `<cache>/test-signing-key` (Ed25519, no passphrase), which only test images trust (SC-10). The project owner creates the release key before D10.1 (decision of the project owner, D07.1). |
| PB-05 | Every download of the build is recorded in `<cache>/fetch/fetch.log`, one line per file: the UTC time, the URL, the size, the SHA-256 and what it was checked against. The netinst image comes from `cdimage.debian.org` with its `SHA256SUMS`, whose `SHA256SUMS.sign` is checked against Debian's CD signing key `DF9B9C49EAA9298432589D76DA87E80D6294BE9B` of the build machine's `debian-role-keys` (package `debian-keyring`) before the image's SHA-256 is (decision of the project owner, D07.1). The fetch follows `cdimage.debian.org`'s redirect to any Debian mirror, over HTTPS only: the signed `SHA256SUMS` is the authority and the mirror only transport; the log names the mirror the image came from (decision of the project owner on D07.1). |

## 3. Packages and repository

| Package | Content |
|---|---|
| `zethro-setup` | The tool, its steps, the managed configuration templates, the systemd first-boot unit |
| `zethro-doctor` | The checker |
| `zethro-update` | The updater |
| `zethro-theme` | GTK overrides, icon overrides, wallpapers, terminal scheme, Plymouth, GRUB and LightDM themes, fonts configuration |
| `zethro-examples` | The example programs and the guides as manual pages |
| `zethro-keyring` | The repository's public key, `/usr/share/keyrings/zethro-archive-keyring.pgp`, and the source `/etc/apt/sources.list.d/zethro.sources` |

| # | Rule |
|---|---|
| RP-01 | Packages are built by `dpkg-deb` from `pkg/<name>/` with a `DEBIAN/control` that pins the Zethro version. |
| RP-02 | The repository is one suite `zethro` with components `main`; its `InRelease` is signed; the public key ships in the image and in the `zethro-keyring` package; apt verifies before install (R-SEC-08). The source names the address of RP-04 with `Signed-By` the keyring file; `late.sh` installs `zethro-keyring` in stage 1 (03-installer IN-05). The doctor checks R-PIPE-04, `zethro-keyring` installed with its key and the source naming it, and R-SEC-08, every source of apt (`sources.list` and `sources.list.d`) naming its key with `Signed-By` and none marked trusted. |
| RP-03 | A release is a tag; the repository holds every release's packages so an old system can update step by step. |
| RP-04 | `conf/repo.zon` holds the repository's address, `https://repo.zethro.invalid/` until the project owner supplies the domain at D10.1; everything that needs the address reads it there. A test image's late command replaces the source with the runner's file server (09-testing MX-09) (decision of the project owner, D07.1). |
| RP-05 | `zig build repo` writes `zig-out/repo/` with the key of `-Dsigning-key`, and `zig build check` writes `zig-out/test-repo/` with the test key, each with the `zethro-keyring` of its key: `pool/main/<first letter>/<name>/<file>.deb`; `dists/zethro/main/binary-amd64/Packages`, each package's control fields with `Filename`, `Size` and `SHA256`; `dists/zethro/Release` with `Origin` and `Label` `Zethro OS`, `Suite` and `Codename` `zethro`, the version, `Date` from the commit date, `Architectures: amd64 all`, `Components: main` and the SHA-256 of each index; and `InRelease`, `Release` clear-signed by `gpg` with the key of PB-04. |
| RP-06 | apt verification on the build machine, in `zig build check`: `apt-get update`, with a private state directory and the repository as a `file:` source, accepts the repository with its key and refuses it with a key generated for the check (decision of the project owner, D07.1). |
| RP-07 | For the update cell, `zig build check` also builds the tree's packages at a test version above the manifest's, `<version>+t1`, into `zig-out/test-next`, and the test repository holds them beside the packages at the manifest's version; the release repository never does (SC-10; decision of the project owner, D07.2). |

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

| # | Rule |
|---|---|
| ZU-01 | `zethro-update` and `zethro-update --undo`, run as root, from the package `zethro-update` (`/usr/sbin/zethro-update`). Each step prints one line, `zethro-update: ...`; the tool exits 0 when it is done and the doctor passes, 1 otherwise, and 2 on a bad argument. |
| ZU-02 | Before anything is installed, `apt-get update`: the `zethro` source must name the keyring with `Signed-By` (RP-02) and its `InRelease` must be fetched and verified, with no `Err:`, `is not signed` or `NO_PUBKEY` for it; otherwise the tool stops with nothing installed (R-SEC-08). A Debian source that does not answer is reported, `zethro-update: <URI> unreachable`, and passed over (decision of the project owner, D07.2). |
| ZU-03 | What will change comes from `apt-get -s full-upgrade`: one line per package, `zethro-update: <package> <old> -> <new>`, or `zethro-update: no change`, which ends the run. A simulation that would remove a package stops the update before anything is installed (03-installer ST-12). The same lines, printed again at the end, are the release's changelog entry. |
| ZU-04 | Before the upgrade, the installed version of every `zethro-*` package is written atomically to `/var/lib/zethro/update/previous`, one `<package> <version>` per line. |
| ZU-05 | The upgrade: `apt-get full-upgrade -y` keeping changed configuration files (`--force-confold`); then `zethro-setup`, whose `apt` step purges the packages the lists dropped (PK-04) and whose `upstream` step installs the extras next to the old and switches their links (UP-03); then `zethro-doctor`, which, its parent process being `zethro-update`, reports its idle figures of R-BASE-03 as not measured, since right after apt the system is not idle (09-testing sec. 5; E, D08.1: memory in use rose with each apt run, 291, 338 then 400 MiB on a 2 GiB server; builder decision, D08.1, owner to confirm); then `/etc/zethro/release`, the version of the installed `zethro-setup`; then `zethro-update: done, release <version>`. A failed apt command shows its error lines, `zethro-update: apt: <line>`, escaped (SC-04). |
| ZU-06 | The undo: each package of `previous` installed at its recorded version from the repository, which holds every release (RP-03), `apt-get install -y --allow-downgrades <package>=<version>`; then `zethro-setup`, which switches the extras' links back to the versions still on disk (UP-03); the doctor, as in ZU-05; the release file; `previous` removed. Without `previous` the undo reports `zethro-update: nothing to undo` and exits 0. |
| ZU-07 | Without `/etc/zethro/release`, the current release is the version of the installed `zethro-setup` (decision of the project owner, D07.2). |

## 5. Website

Static, generated by `zig build site` from the repository (R-PIPE-07): home with one
screenshot and one download button per edition; downloads with checksums and signatures;
install guide; user and administrator guides; changelog from the tags; screenshots from the
matrix. The design uses the tokens of 04-desktop sec. 2. No script, no tracking, a
Content-Security-Policy on every page. Hosted as static files on GitHub Pages from 1.0;
there is no other host (D-12).

| # | Rule |
|---|---|
| WS-01 | `zig build site` writes `zig-out/site/` from the repository alone: the pages of `site/` and the guides of `docs/guides/` in the Markdown of WS-05, the stylesheet from `theme/design.zon` (WS-07), the mark `theme/mark/zethro-mark.svg` as favicon and header, the screenshots of `site/screens/`, chosen from the matrix's output and committed at each release, and the changelog of WS-08. With `-Dsums=<SHA256SUMS>` the download page lists each image's SHA-256; without it, each image's name and the links (builder decisions, D09.1, owner to confirm). |
| WS-02 | The pages: the home, with one screenshot and one download button per edition; the downloads, each image of `zethro-os-<version>-<edition>-amd64.iso` with its checksum line and the links to `SHA256SUMS`, its signature `SHA256SUMS.sig` and the release key `zethro-archive-keyring.pgp`, under `<repository>/images/<version>/`, the address of `conf/repo.zon` (RP-04); the install, user and administrator guides; the screenshots; the changelog. |
| WS-03 | One HTML encoder writes every text and attribute value (`&`, `<`, `>`, `"`, `'` escaped; SC-04). A link is a page or file of the site by a relative path of `a-z`, `0-9`, `.`, `-`, `_` and `/`, without `..`, or an `https://` address of the repository's host; anything else is written as text. |
| WS-04 | Every page starts `<!DOCTYPE html>`, `<html lang="en">`, and carries in its head `<meta charset="utf-8">`, the policy `<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self'; style-src 'self'; base-uri 'none'; form-action 'none'">`, since GitHub Pages sets no header, and `<meta name="referrer" content="no-referrer">`. No script, no inline style, no resource from another host, no form. |
| WS-05 | The Markdown of the site: headings `#` to `###`, paragraphs, lists of `-` and `1.`, fenced code blocks, tables of `|` rows, `` `code` ``, `**strong**` and links `[text](target)`; anything else is text. |
| WS-06 | The site's check, the last part of `zig build site`: each page is well-formed (every element closed, every attribute quoted, polyglot HTML), uses only the elements and attributes of the generator's allow-list, has the head of WS-04, no `script` element, no `style` attribute or one whose name starts `on`, an `alt` on every `img`, and every link of the site resolves to a file written; a finding fails the step (builder decision, D09.1: the build machine has no HTML validator, and the pages use a fixed subset). |
| WS-07 | `site.css` takes the colours of `design.zon`: the dark variant, the light one under `prefers-color-scheme: light`; the fonts by name, Inter then the system's sans serif, JetBrains Mono for code; no font file, since the policy loads none. |
| WS-08 | The changelog lists the tags `v<MAJOR>.<MINOR>.<PATCH>`, newest first, each with its date (`git for-each-ref`, by argument vector) and the titles of the increments of its release in the status table of `docs/execution_plan.md`; without git or tags it says that no release is tagged (builder decision, D09.1: the tags are lightweight, so a tag has no message of its own). |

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
| 9 | 2026-10-24 | PB-01 the commit date; PB-04 `-Dsigning-key` and the test key; PB-05 the fetch log and the netinst; `zethro-keyring`; RP-04 to RP-06 (D07.1 decisions) |
| 10 | 2026-10-28 | Steps 2 and 3: the pool in the image's repository; PB-05: the redirect to a mirror (D07.1 decisions) |
| 11 | 2026-10-29 | PB-01: the commit date read by each tool when it runs, `SOURCE_DATE_EPOCH` without git (CI on D07.1) |
| 12 | 2026-10-29 | ZU-01 to ZU-07, `zethro-update`; RP-07, the test version (D07.2 decisions) |
| 13 | 2026-10-29 | ZU-05, ZU-06: the doctor without its idle figures under `zethro-update` (D08.1, builder decision) |
| 14 | 2026-10-29 | Sec. 5: WS-01 to WS-08, the website (D09.1, builder decisions) |
