# Evidence: release 1.0.1

Tag `v1.0.1` at `be6f0d3` (D10.9 merged; the shipped binaries on x86-64-v2). Commands run on
the build machine on 2026-11-01 (UTC) in a fresh clone of the repository of record at the
tag, `/store/zethro/build/v1.0.1`, the clone that staged the release (08-pipeline RL-11,
RL-12); output trimmed to the result lines. Mark: E observed on the build machine.

State: **signed and verified locally; publication waits for the repository's address.**
The document root of `https://repo.zethro.pro/` does not exist yet: it will be an object
store with a custom domain, set up by the project owner before launch (decision of the
project owner, 2026-11-02). The publish artefact is `/store/zethro/build/v1.0.1-www`.

## 1. The release

| Step | Start (UTC) | Result |
|---|---|---|
| `zig build release -Dcache=/store/zethro/cache -Drelease-key=/store/zethro/release/zethro-release.asc -Dhandover=/store/zethro/release` | 19:21:03 | `Build Summary: 92/92 steps succeeded`, the release cells among them; ended 20:06:38 |
| The project owner's two signatures, in their own session | - | `signed/InRelease`, `signed/SHA256SUMS.sig`, verified good by the owner with the release key |
| `zig build release-adopt -Dsigned=/store/zethro/release/1.0.1/signed` | 21:17:11 | `release: 1.0.1 staged, signed by 2E86F711F7565CB0060620968986AD054C013545` |
| `zig build publish -Dpublish=/store/zethro/build/v1.0.1-www` | 21:17 | exit 0; 15 files, 2402019796 bytes |

The request replaced the one of the tag's earlier commit:

| File signed | SHA-256 |
|---|---|
| `request/Release` | `972ddc6d8efc3d3d9ceaac7ab0093071c32b37da18b51d54fe2bf86f6a61da03` |
| `request/SHA256SUMS` | `5455a3fd3faac5a526205801f8ccb63bd71d40305253ef8ae3d701e665cc12b7` |

| Image | Bytes | SHA-256 |
|---|---|---|
| `zethro-os-1.0-desktop-amd64.iso` | 1398603776 | `b75bfabbd9139e95fcfbf8f319f8ccfc172832092d4816bd97b44499bbf564c7` |
| `zethro-os-1.0-server-amd64.iso` | 978649088 | `fd2f9ab1762e51bed69204ccdb70049f7a02bb34a478ec76415f1fadf2231895` |

The server image's pool holds `zethro-doc_1.0.1_all.deb`; its `zethro-setup` has no `ymm`
instruction (x86-64-v2) and carries its copyright file (E). The desktop stick of the
hardware test is written from the desktop image above.

## 2. What passed

The publish artefact served by `busybox httpd` on `127.0.0.1:8411`, then RL-08's checks
but the site's, by the tool `zig build release-verify` runs, without `--site`:

```
$ release verify --url http://127.0.0.1:8411/ --version 1.0.1 --work zig-out/release-verify \
    --user zethro
release-verify: zethro-os-1.0-desktop-amd64.iso matches SHA256SUMS
release-verify: zethro-os-1.0-server-amd64.iso matches SHA256SUMS
release-verify: http://127.0.0.1:8411/ release 1.0.1: signature, images and repository verified
```

The signature of `SHA256SUMS` with the published key, both images against it, and the
repository through apt with that key alone (E, 21:17:38, exit 0). The loopback server was
stopped after.

## 3. What waits

| Item | Why | When |
|---|---|---|
| The site's download links (RL-08) | `download.html` links the five files below `https://repo.zethro.pro/images/1.0.1/`; against the loopback address `zig build release-verify -Durl=http://127.0.0.1:8411/` stops at `release: failed: SiteLinks`, as it must | When the address answers |
| Publication | The object store and its custom domain do not exist yet | The project owner, before launch |
| The full verify from the address | As above; the address is not tried before then | After publication |

Once the address answers, the contents of `/store/zethro/build/v1.0.1-www/` copied to the
object store's root as they are, in the clone that staged the release:

```
$ cd /store/zethro/build/v1.0.1
$ zig build release-verify -Durl=https://repo.zethro.pro/
```

Its last line is to be `release-verify: https://repo.zethro.pro/ release 1.0.1: signature,
images and repository verified`, after `release-verify: the site links the 5 files below
https://repo.zethro.pro/images/1.0.1/`.

## 4. Kept

| Path | What |
|---|---|
| `/store/zethro/build/v1.0.1` | The clone that staged and adopted the release, with `zig-out/release/` |
| `/store/zethro/build/v1.0.1-www` | The publish artefact |
| `/store/zethro/release/1.0.1/` | The request and the two signatures |
| `/store/zethro/build/v1.0.1-superseded` | The clone of the tag's earlier commit, whose request was replaced unsigned |

## 5. Full verify from the address

Run in `/store/zethro/build/v1.0.1`, foreground, timeout 580 s, the command of section 3:

```
$ zig build release-verify -Durl=https://repo.zethro.pro/
release: curl failed: curl: (22) The requested URL returned error: 401
release: failed: CommandFailed
Build Summary: 1/3 steps succeeded (1 failed)
```

Result: failed, not verified. The address answers every path with HTTP 401 (`/`,
`/SHA256SUMS`, `/dists/stable/InRelease`), served by the CDN in front of it, so the
publication is not readable anonymously. Nothing was changed to make it pass; no retry.
The command was run once; the `release-verify:` and `site links` lines were never reached.

## 6. Full verify from the address, second run

Run in `/store/zethro/build/v1.0.1`, foreground, timeout 580 s, the command of section 3:

```
$ zig build release-verify -Durl=https://repo.zethro.pro/ --summary all
Build Summary: 3/3 steps succeeded
release-verify success
+- run exe release success 2m
```

Result: passed, exit 0. The build step requires `release-verify: ` in the tool's standard
output, and the build prints that output only on failure, so the tool's last line
(`release 1.0.1: signature, images and repository verified`) is not shown here; the step's
success is the evidence. The command ran twice in this session: the first run printed nothing
and its exit status was not captured; the second, recorded above, exited 0.
