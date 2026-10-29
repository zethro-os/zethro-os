# Releasing Zethro OS

Revision 1, 2026-10-29. How a release is made, published and checked (08-pipeline sec. 6,
R-PIPE-06). A release is the tag `v<version>` of `build.zig.zon` on `main`, which the project
owner creates; the pipeline does everything else.

## 1. When

| Event | Release |
|---|---|
| A Debian point release | Within one week: `MAJOR.MINOR.PATCH` with the patch number raised (R-PIPE-06) |
| An increment of the plan accepted for a release of `docs/REQUIREMENTS.md` sec. 3 | `MAJOR.MINOR.0` of that release |

## 2. A Debian point release

The build machine's nightly service (`conf/host/zethro-matrix.service`) looks for one every
night before it runs the matrix:

1. `zig build point-release -Dcache=<cache> -Dcommit=true -Dpush=true` (RL-01 to RL-03).
   Nothing new: `point-release: <netinst> is current`, and the night goes on as before. A
   new point release: its netinst fetched and checked against Debian's signed `SHA256SUMS`,
   the pool resolved again against the signed index of that point release, the version's
   patch number raised, and the three files committed on `dev/point-<major>.<minor>` and
   pushed.
2. The service runs the full matrix on that commit; its report is
   `zig-out/matrix/report.md` of the nightly clone.
3. The project owner reads the report and the diff, opens the pull request, merges it and
   creates the tag `v<version>` on the merge.
4. On the build machine, at the tag: `zig build release`, `zig build publish`, `zig build
   release-verify` (sec. 3).

The days between Debian's point release and the published release are the night that finds
it, the owner's review, and the release run: within one week with a day's review.

## 3. The release run

From a clean clone at the tag, with the release key (PB-04):

```
$ git clone --branch v<version> <repository> zethro-release && cd zethro-release
$ zig build release -Dcache=<cache> -Dsigning-key=<GnuPG home>
$ zig build publish -Dpublish=<document root of the repository's address>
$ zig build release-verify -Durl=<the repository's address>
```

`release` refuses a tree that is not exactly the tag, and fails on any failed step: the
product images, the repository, the full matrix, the checksums and their signature, the site
(RL-04 to RL-06). It stages `zig-out/release/repo/`, the repository's document root with
the images under `images/<version>/`, and `zig-out/release/site/`, the website. `publish`
copies the document root into place, the indexes last, and never changes a published file
(RL-07); the site goes to GitHub Pages from `zig-out/release/site/` (08-pipeline sec. 5).
`release-verify` then does what a user does: checks the signature of `SHA256SUMS` with the
published key, each image against it, the repository with apt, and the site's download links
(RL-08).

## 4. The rehearsal

Before the first release, and whenever this procedure changes, the pipeline is rehearsed end
to end with test values (RL-09; decision of the project owner, D10): a fresh clone whose
`conf/base.zon` names the point release before the pinned one, a test key made by `repo key`,
a test address on the build machine's loopback served by `busybox httpd` and written to the
clone's `conf/repo.zon`, and a test tag created in that clone alone and never pushed.
`evidence/D10.2.md` holds the first rehearsal and its times.

## 5. Keys and addresses

| Item | Where | Whose |
|---|---|---|
| The release key | A GnuPG home on the build machine with one secret key, never in the repository (PB-04) | The project owner's |
| The repository's address | `conf/repo.zon` (RP-04) | The project owner's, at D10.3 |
| The mirror | The document root `publish` writes | The project owner's, at D10.3 |
| The tag | `v<version>` on `main` | The project owner's |
