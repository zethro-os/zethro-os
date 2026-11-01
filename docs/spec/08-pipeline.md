# 08 Pipeline, packages, updates, website

Specification chapter 8. Revision 20, 2026-11-01. Depends on: 01-overview, 02-base, 03-installer.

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
| `zig build release` | At the tag: the product images, `repo`, the full `matrix`, checksums, signatures, `site`, staged in `zig-out/release/`; refuses if any step failed (sec. 6) |
| `zig build point-release` | Pins a newer Debian point release (sec. 6) |
| `zig build publish` | Copies the staged release into the repository's document root (sec. 6) |
| `zig build release-verify` | Checks the published release from its address as a user would (sec. 6) |

The live image and Calamares (R-INST-06, release 2.0; L-02) have no pipeline step before 2.0.

## 2. Image build

| Step | Action | Rule |
|---|---|---|
| 1 | Fetch Debian's netinst image for the pinned point release and verify its signature and checksum | PB-01, PB-05 |
| 2 | Fetch the packages of the image's pool (what stage 1 installs beyond the netinst, 03-installer IN-07) once from `deb.debian.org`, each pinned by version and SHA-256 in `conf/packages/pool.lock`, with `curl` restricted to HTTPS; a cached file is used when its checksum matches the lock | PB-01 |
| 3 | Unpack the image tree; add the pool to the image's package repository with its indexes (IN-07), the preseed, the Zethro packages, the key, the boot menu and theme; from D06.1 the installer's templates and scripts (03-installer IN-08, IN-09), the tool `zethro-di` (IN-11), the second initrd packed from the installer skin and the boot menu skins (IN-12, 04-desktop BT-01) | - |
| 4 | Rebuild the ISO (xorriso) with the same UEFI and BIOS boot layout as Debian's | PB-02 |
| 5 | Boot the result in QEMU, UEFI and BIOS, install unattended, verify the system boots and the doctor passes | PB-03 |
| 6 | Write `SHA256SUMS` and sign it; name the image `zethro-os-<version>-<edition>-amd64.iso`; `<version>` is the version in `build.zig.zon`; a release tag equals it | PB-04 | Signing uses the project owner's release key, which stays in the owner's own keyring: the build user never holds it, and it is never in the repository (decision of the project owner, D10.3). The build has the key's public half, given as `-Drelease-key=<file>`, armored or binary OpenPGP, which must hold exactly one public key and no secret one, its primary key's fingerprint the pin `.key` of `conf/repo.zon`; the build turns it into the binary keyring `zig-out/keyring/zethro-archive-keyring.pgp`, which gpgv and apt read. `zig build repo`, a product image (its `zethro-keyring`) and `release` fail without `-Drelease-key` or with another key. The release's two signatures are made by the owner in their own session (RL-11) and taken in by `release-adopt` (RL-12). The matrix signs with a test key generated per build in `<cache>/test-signing-key` (Ed25519, no passphrase), which only test images trust (SC-10). |

| # | Rule |
|---|---|
| PB-01 | Every input is pinned: Debian point release, snapshot date, package versions, upstream archive checksums. Two builds from the same commit produce identical images (R-PIPE-02); timestamps and identifiers in the image come from the commit date. From D07.1 the commit date of `HEAD` is the `SOURCE_DATE_EPOCH` of every step: the file times in the packages, the cpio of the skin and the ISO's dates and volume identifiers; the repository's `Release` takes it as its `Date`. Each tool reads it when it runs, `git log -1 --format=%ct` in the repository, never the build's configuration, so a step that needs no date runs without git (lint and unit tests in GitHub Actions); without git, or outside a repository, `SOURCE_DATE_EPOCH` given to the build stands for it. An image is not built without either; a package or the repository is, with the current time. The test repository's `InRelease` is signed at build time, the release repository's by the project owner at the release (RL-11); neither is in an image. |
| PB-02 | The image boots on UEFI (with Secure Boot, since Debian's signed components are reused unchanged) and BIOS. |
| PB-03 | No image is published that did not install and verify itself in the emulator. |
| PB-04 | Signing uses a key kept on the build machine, never in the repository; `zig build release` fails without it. From D07.1 the key is a GnuPG home directory holding one secret signing key, given as `-Dsigning-key=<dir>`; `zig build repo`, a product image (its `zethro-keyring`) and `release` fail without it. The matrix signs with a test key generated per build in `<cache>/test-signing-key` (Ed25519, no passphrase), which only test images trust (SC-10). The project owner creates the release key before D10.1 (decision of the project owner, D07.1). |
| PB-05 | Every download of the build is recorded in `<cache>/fetch/fetch.log`, one line per file: the UTC time, the URL, the size, the SHA-256 and what it was checked against. The netinst image comes from `cdimage.debian.org` with its `SHA256SUMS`, whose `SHA256SUMS.sign` is checked against Debian's CD signing key `DF9B9C49EAA9298432589D76DA87E80D6294BE9B` of the build machine's `debian-role-keys` (package `debian-keyring`) before the image's SHA-256 is (decision of the project owner, D07.1). The fetch follows `cdimage.debian.org`'s redirect to any Debian mirror, over HTTPS only: the signed `SHA256SUMS` is the authority and the mirror only transport; the log names the mirror the image came from (decision of the project owner on D07.1). |

## 3. Packages and repository

| Package | Content |
|---|---|
| `zethro-setup` | The tool, its steps, the managed configuration templates, the systemd first-boot unit |
| `zethro-doctor` | The checker, `/usr/bin/zethro-doctor`, with the link `/usr/sbin/zethro-doctor`, since an updater of a release before 1.0.1 calls it there; `zethro why` by the link `/usr/bin/zethro` (05-shell-tools ZW-01); the manual pages `zethro(1)` and `zethro-doctor(1)` (D10.7) |
| `zethro-update` | The updater |
| `zethro-theme` | GTK overrides, icon overrides, wallpapers, terminal scheme, Plymouth, GRUB and LightDM themes, fonts configuration |
| `zethro-examples` | The example programs and the guides as manual pages |
| `zethro-keyring` | The repository's public key, `/usr/share/keyrings/zethro-archive-keyring.pgp`, and the source `/etc/apt/sources.list.d/zethro.sources` |

| # | Rule |
|---|---|
| RP-01 | Packages are built by `dpkg-deb` from `pkg/<name>/` with a `DEBIAN/control` that pins the Zethro version. |
| RP-02 | The repository is one suite `zethro` with components `main`; its `InRelease` is signed; the public key ships in the image and in the `zethro-keyring` package; apt verifies before install (R-SEC-08). The source names the address of RP-04 with `Signed-By` the keyring file; `late.sh` installs `zethro-keyring` in stage 1 (03-installer IN-05). The doctor checks R-PIPE-04, `zethro-keyring` installed with its key and the source naming it, and R-SEC-08, every source of apt (`sources.list` and `sources.list.d`) naming its key with `Signed-By` and none marked trusted. |
| RP-03 | A release is a tag; the repository holds every release's packages so an old system can update step by step. |
| RP-04 | `conf/repo.zon` holds the repository's address, `https://repo.zethro.pro/`, the project owner's domain (decision of the project owner, 2026-10-30), and `.key`, the fingerprint of the release key's primary key, 40 hexadecimal digits in capitals, `2E86F711F7565CB0060620968986AD054C013545` (PB-04; decision of the project owner, D10.3); everything that needs either reads it there. It is HTTPS, or for the rehearsal of RL-09 `http://127.0.0.1:<port>/`, the one address with a port. A test image's late command replaces the source with the runner's file server (09-testing MX-09) (decision of the project owner, D07.1). |
| RP-05 | `zig build repo` writes `zig-out/repo/` with the `zethro-keyring` of the release key, without `InRelease`, which the project owner signs at the release (RL-11); `zig build check` writes `zig-out/test-repo/` with the test key and its `zethro-keyring`, signed. Each holds: `pool/main/<first letter>/<name>/<file>.deb`; `dists/zethro/main/binary-amd64/Packages`, each package's control fields with `Filename`, `Size` and `SHA256`; `dists/zethro/Release` with `Origin` and `Label` `Zethro OS`, `Suite` and `Codename` `zethro`, the version, `Date` from the commit date, `Architectures: amd64 all`, `Components: main` and the SHA-256 of each index; and, signed, `InRelease`, `Release` clear-signed with SHA-512. |
| RP-06 | apt verification on the build machine, in `zig build check`: `apt-get update`, with a private state directory and the repository as a `file:` source, accepts the repository with its key and refuses it with a key generated for the check (decision of the project owner, D07.1). |
| RP-07 | For the update cell, `zig build check` also builds the tree's packages at a test version above the manifest's, `<version>+t1`, into `zig-out/test-next`, and the test repository holds them beside the packages at the manifest's version; the release repository never does (SC-10; decision of the project owner, D07.2). |
| RP-08 | Each Zethro package carries `/usr/share/doc/<name>/changelog`, newest first, one entry per release of `conf/releases.zon` up to its own version, in Debian's format: `<name> (<version>) zethro; urgency=medium`, a line `  * <increments>`, the trailer line with the commit date of PB-01; `conf/releases.zon` names each release from 1.0.0 with its increments, and a build of a version it lacks fails, but for the test version of RP-07, `<version>+t1`, which takes its release's entry under its own version (D10.6). `zethro why` reads the first entry (05-shell-tools ZW-01). |
| RP-09 | Each Zethro package carries `/usr/share/doc/<name>/copyright` in Debian's machine-readable format 1.0: `Upstream-Name: Zethro OS`, the contact of `NOTICE`, and `Files: *` under `Apache-2.0` with the copyright line of R-DOC-01. `zethro-theme` adds the stanzas of `theme/LICENSES`: the wallpapers and icons under `CC-BY-SA-4.0`, the mark and the wordmark with all rights reserved and the trademark policy. Each licence's text is named by its file in `/usr/share/common-licenses/` (decision of the project owner, D10.9). |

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
| ZU-01 | `zethro-update` and `zethro-update --undo`, run as root, from the package `zethro-update` (`/usr/sbin/zethro-update`). Each step prints one line, `zethro-update: ...`; the tool exits 0 when it is done and the doctor passes, 1 otherwise, 2 on a bad argument, 3 without root, 4 when the zethro repository is unreachable (ZU-02); `--help` prints its usage, exit 0 (05 DV-03). |
| ZU-02 | Before anything is installed, `apt-get update`: the `zethro` source must name the keyring with `Signed-By` (RP-02) and its `InRelease` must be fetched and verified, with no `Err:`, `is not signed` or `NO_PUBKEY` for it; otherwise the tool stops with nothing installed (R-SEC-08). From D10.7 (decision of the project owner) the tool tells the two failures of the zethro repository apart, by apt's lines for its URI and the indented lines under them: a line about the signature or the key (`NO_PUBKEY`, `not signed`, `signature`, `GPG error`, `OpenPGP`, `EXPKEYSIG`, `BADSIG`) stops it with `zethro-update: the zethro repository is not verified; nothing installed`, exit 1; an `Err:` without one, or no `InRelease` fetched, with `zethro-update: the zethro repository is unreachable; nothing installed`, exit 4, so a later run may simply try again. A Debian source that does not answer is reported, `zethro-update: <URI> unreachable`, and passed over (decision of the project owner, D07.2). |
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
| WS-02 | The pages: the home, with one screenshot and one download button per edition; the downloads, each image of `zethro-os-<version>-<edition>-amd64.iso` with its checksum line and the links to `SHA256SUMS`, its signature `SHA256SUMS.sig` and the release key `zethro-archive-keyring.pgp`, under `<repository>/images/<release>/`, `<release>` the full version of `build.zig.zon` (RL-05), the address of `conf/repo.zon` (RP-04); the install, user and administrator guides; the screenshots; the changelog. |
| WS-03 | One HTML encoder writes every text and attribute value (`&`, `<`, `>`, `"`, `'` escaped; SC-04). A link is a page or file of the site by a relative path of `a-z`, `0-9`, `.`, `-`, `_` and `/`, without `..`, or an `https://` address of the repository's host; anything else is written as text. |
| WS-04 | Every page starts `<!DOCTYPE html>`, `<html lang="en">`, and carries in its head `<meta charset="utf-8">`, the policy `<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self'; style-src 'self'; base-uri 'none'; form-action 'none'">`, since GitHub Pages sets no header, and `<meta name="referrer" content="no-referrer">`. No script, no inline style, no resource from another host, no form. |
| WS-05 | The Markdown of the site: headings `#` to `###`, paragraphs, lists of `-` and `1.`, fenced code blocks, tables of `|` rows, `` `code` ``, `**strong**` and links `[text](target)`; anything else is text. |
| WS-06 | The site's check, the last part of `zig build site`: each page is well-formed (every element closed, every attribute quoted, polyglot HTML), uses only the elements and attributes of the generator's allow-list, has the head of WS-04, no `script` element, no `style` attribute or one whose name starts `on`, an `alt` on every `img`, and every link of the site resolves to a file written; a finding fails the step (builder decision, D09.1: the build machine has no HTML validator, and the pages use a fixed subset). |
| WS-07 | `site.css` takes the colours of `design.zon`: the dark variant, the light one under `prefers-color-scheme: light`; the fonts by name, Inter then the system's sans serif, JetBrains Mono for code; no font file, since the policy loads none. |
| WS-08 | The changelog lists the tags `v<MAJOR>.<MINOR>.<PATCH>`, newest first, each with its date (`git for-each-ref`, by argument vector) and the titles of the increments of its release in the status table of `docs/execution_plan.md`; without git or tags it says that no release is tagged (builder decision, D09.1: the tags are lightweight, so a tag has no message of its own). |

## 6. Releases

A release is a tag `v<version>` the project owner creates on `main` (RP-03); the pipeline
does the rest (R-PIPE-06). `docs/RELEASING.md` is the procedure.

| Command | Does |
|---|---|
| `zig build point-release -Dcache=<dir>` | Looks for a newer Debian point release; when there is one, pins it: `conf/base.zon`, `conf/packages/pool.lock`, the version's patch number (RL-01 to RL-03); with `-Dcommit=true` commits them on `dev/point-<major>.<minor>`, with `-Dpush=true` also pushes that branch |
| `zig build release -Dcache=<dir> -Drelease-key=<file> -Dhandover=<dir>` | At the tag: the product images, the repository, the full matrix, `SHA256SUMS`, the site, staged in `zig-out/release/` unsigned; then the signing request in `<handover>/<version>/` (RL-04 to RL-06, RL-11) |
| `zig build release-adopt -Dsigned=<dir>` | Checks the project owner's two signatures against the staged release and the pinned key, and completes the staged release (RL-12) |
| `zig build publish -Dpublish=<dir>` | Copies the staged release into the repository's document root, the indexes last (RL-07) |
| `zig build release-verify -Durl=<address>` | Checks the published release from its address as a user would (RL-08) |

| # | Rule |
|---|---|
| RL-01 | The point release: `SHA256SUMS` and `SHA256SUMS.sign` of `https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/`, the signature checked as PB-05 checks it; the netinst they name, `debian-<major>.<minor>.<patch>-amd64-netinst.iso`, compared with the pin of `conf/base.zon`. The same name ends the run with `point-release: <name> is current`; an older one, or a major release other than the pin's, stops it; a newer one is fetched and checked as PB-05 fetches the pinned one, from its own directory `https://cdimage.debian.org/debian-cd/<major>.<minor>.<patch>/amd64/iso-cd`. |
| RL-02 | The pool of 03-installer IN-07 resolved again as IN-07's V states: the signed trixie index of the mirror of `conf/base.zon`, fetched by `apt-get update` into a private state directory under the cache with an empty dpkg status and `debian-archive-keyring`, whose `InRelease` must name `Version: <major>.<minor>`; per edition and per firmware, `apt-get -s --no-install-recommends install` of the packages of priority required and important, `linux-image-amd64`, the edition's lists, the firmware's list and `options.list`, Zethro's own packages aside; the union of the two firmwares per edition, less the packages of the new netinst's `Packages` files of `main` and `contrib` at the same version, as IN-07's V subtracts them (E, D10.2: six firmware packages of the netinst's `non-free-firmware` are also in the pool, which carries them twice and harmlessly; builder decision, D10.2); an entry only one edition needs names it in `Edition`; each entry's `Filename`, `Size` and `SHA256` from the index. A list package the index lacks stops the run with nothing written. |
| RL-03 | The run writes three files and nothing else: `conf/packages/pool.lock` under a header that names the point release, the netinst and the index's date; `conf/base.zon` with the new release, snapshot (the day after the index's date, `T000000Z`), image name, digest and directory, its comments kept; and `build.zig.zon` with the patch number raised by one. `conf/base.zon` and the lock's header come from the tool's templates, so a run reproduces them byte for byte from the same Debian files (a unit test holds the committed files to the templates). With `-Dcommit=true` it commits them, by argument vector, on the branch `dev/point-<major>.<minor>` created from `HEAD` (replaced when it exists, so a second night's run starts over), with the message `point-release: Debian <release>` and the trailer of `docs/PROCESS.md`; with `-Dpush=true` it pushes that branch to `origin`, replacing it there (builder decision, D10.2: the branch is the pipeline's own). The nightly unit then runs the full matrix on that commit; the review, the merge and the tag follow `docs/RELEASING.md`. |
| RL-04 | `zig build release` refuses before any image, repository or cell is built unless `HEAD` is the tag `v<version>` of `build.zig.zon` and the tree has no change (`git describe --exact-match --tags HEAD`, `git status --porcelain`, by argument vector); without `-Drelease-key`, with a key other than the pin, or without `-Dhandover` it fails as PB-04 and RL-11 say. |
| RL-05 | The release stages `zig-out/release/`, replaced, never merged into: `repo/`, the document root of the repository's address, with the `zethro` repository of RP-05 and `images/<release>/`, `<release>` the full version of `build.zig.zon`, the tag without its `v`, so a point release never replaces a published image, which holds both product images, `SHA256SUMS` of the two, and the key's public half, `zethro-archive-keyring.pgp`; and `site/`, the site of WS-01 built with that `SHA256SUMS`. It is staged only after the full matrix passed (PB-03). `release-adopt` adds `SHA256SUMS.sig`, the detached signature, `dists/zethro/InRelease`, and `MANIFEST`, one line per file of `repo/`, its SHA-256, two spaces and its path, sorted by path (RL-12); `publish` refuses a staged release without `MANIFEST`. |
| RL-06 | The build user never signs a release and never reads the project owner's keyring. `release` ends with the signing request of RL-11 and prints `release: <version> built, waiting for signatures in <handover>/<version>/signed`; nothing of the key is on the build user's side but its public half. |
| RL-07 | `zig build publish -Dpublish=<dir>` copies `repo/` of the staged release below `<dir>`, checking each file against `MANIFEST` before it lands: the pool and the images first, then `dists/zethro/` with `InRelease` last, each file written beside its target and renamed into place, so a client never sees an index that names a file not yet there. A file that exists at the same path with other contents stops the run before anything is written: a release never changes a published file (RP-03), but for the indexes of `dists/`. |
| RL-08 | `zig build release-verify -Durl=<address>` is a user's view: `SHA256SUMS`, `SHA256SUMS.sig` and the key fetched from `<address>images/<release>/`, the signature checked with `gpgv` against that key; each image fetched and checked against `SHA256SUMS`; `apt-get update` with a private state directory and the source of RP-02 naming `<address>` and the key, which must fetch and verify `InRelease`; then `apt-get download zethro-keyring` from it, whose version must be the release's; and, with the staged site, its download page's links below `<address>images/<release>/` must name exactly the five files verified. The address passes RP-04's check; `http://127.0.0.1:<port>/` is accepted for a rehearsal (RL-09). |
| RL-09 | The rehearsal of R-PIPE-06 (decision of the project owner, D10): in a fresh clone, `conf/base.zon` set back to the point release before the pinned one; `point-release -Dcommit=true` pins the pinned one again, which must reproduce the committed `conf/base.zon` and `pool.lock`; then, with a test key made by `repo key`, a test address on the build machine's loopback served by `busybox httpd` and the test key's fingerprint, both written to the clone's `conf/repo.zon` and committed, and a test tag created in that clone alone and never pushed, `release`, the signatures, `release-adopt`, `publish` and `release-verify`. The test key is generated by a second local account, `zsigner`, in its own keyring, which signs the request as RL-11 says the owner does; the build user reaches that account only through the commands the project owner runs for it, and its handover is `/store/zethro/release/rehearsal` (decision of the project owner, D10.3). Its times from the first command to the verified release are the evidence of the week. |
| RL-10 | The expectation files name the release as `@VERSION@`, which the runner and the lint replace with the version of `build.zig.zon` (09-testing sec. 3), so a point release changes no test file. |
| RL-11 | The signing request (decision of the project owner, D10.3). `-Dhandover=<dir>` names an absolute directory, on the build machine `/store/zethro/release`, which the administrator gives a group that holds the build user and the signer, setgid, so what the build creates there is the group's (`docs/guides/admin.md`). `release` writes `<dir>/<version>/request/`, replaced, mode 0750: `Release`, a copy of the staged `dists/zethro/Release`; `SHA256SUMS`, a copy of the staged one; and `REQUEST`: the version, the commit, the fingerprint of the pin, the SHA-256 of the two files, the two signing commands, `gpg -u <fingerprint> --digest-algo SHA512 --clearsign -o signed/InRelease request/Release` and `gpg -u <fingerprint> --digest-algo SHA512 --detach-sign -o signed/SHA256SUMS.sig request/SHA256SUMS`, run in `<dir>/<version>/`, and `zig build release-adopt -Dsigned=<dir>/<version>/signed`. It creates `<dir>/<version>/signed/`, mode 0770, empty; a `signed/` that holds anything stops `release` before the request is written, since the build user removes none of the signer's files. The signer reads `REQUEST` and the two files and signs with `gpg` alone: the build gives the signer no program to run. |
| RL-12 | `zig build release-adopt -Dsigned=<dir>`, in the clone that staged the release, takes the signatures in only if every check passes, and changes nothing otherwise: `<dir>` holds exactly `InRelease` and `SHA256SUMS.sig`, regular files of at most 64 KiB; `InRelease` is one clear-signed message, `-----BEGIN PGP SIGNED MESSAGE-----` its first line, `Hash: SHA512` its second, one signature block, nothing after `-----END PGP SIGNATURE-----`; `gpgv --status-fd` with the staged public half alone as its keyring, whose primary fingerprint is checked again against the pin, reports for each file exactly one `GOODSIG` and one `VALIDSIG`, the latter's primary-key fingerprint the pin and its hash algorithm SHA-512 (10), and no `BADSIG`, `ERRSIG`, `EXPSIG`, `EXPKEYSIG`, `REVKEYSIG` or `NO_PUBKEY`; the text gpgv writes out of `InRelease` is the staged `Release` byte for byte; `SHA256SUMS.sig` verifies over the staged `SHA256SUMS`. Then `InRelease` goes to `repo/dists/zethro/`, `SHA256SUMS.sig` to `repo/images/<release>/`, `MANIFEST` is written, and it prints `release: <version> staged, signed by <fingerprint>`. |

## 7. Revisions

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
| 15 | 2026-10-29 | Sec. 6: RL-01 to RL-10, the point release, the release, its publication, its check and the rehearsal; RP-04 the rehearsal's address; WS-02 the images below the full version (D10 decisions, D10.2) |
| 16 | 2026-10-30 | RP-04: the repository's address `https://repo.zethro.pro/` (decision of the project owner) |
| 17 | 2026-10-30 | PB-04: the release key in the project owner's keyring, its public half and fingerprint pin in the build; RP-04 `.key`; RP-05 the release repository unsigned until adopted; RL-04 to RL-06, RL-09: the signing request; RL-11 the request, RL-12 `release-adopt` (D10.3, decisions of the project owner) |
| 18 | 2026-10-31 | RP-08: the package changelog from `conf/releases.zon`; `zethro why` in `zethro-doctor` (D10.6) |
| 19 | 2026-10-31 | `zethro-doctor` in `/usr/bin` with a link in `/usr/sbin`; ZU-01, ZU-02: unreachable told from unverified, exit 4 (D10.7, decisions of the project owner) |
| 20 | 2026-11-01 | RP-09: the copyright file of every Zethro package (D10.9, decision of the project owner) |
