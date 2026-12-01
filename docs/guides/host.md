# The build host

Revision 1, 2026-10-30. How a bare Debian 13 machine becomes a build host of Zethro OS: one
that builds, tests, rehearses and releases (`docs/BUILD.md`, `docs/RELEASING.md`). Both
build hosts of `docs/PROCESS.md` sec. 4 are set up by this page, the same way, so they stay
twins (sec. 4.1). Each step is done once, as root unless it says `zethro`, and ends with its
check. The administrator guide's build-machine section is the short form of steps 5 to 8.

## 1. The machine

| Item | Value |
|---|---|
| Processor | amd64 with virtualisation (VT-x or AMD-V) on in the firmware; 16 threads or more |
| Memory | 32 GiB or more; the cells run as many at once as their memory claims allow (09-testing MX-07): guest memory, the edition's disk limit and 1 GiB, at most four |
| Disk | The system, and a file system for `/store` of 250 GB or more: the cache holds the images, the pool and the previous release (about 80 GB) |

| Twin | Memory | 8 GiB desktops at once (15360 MiB each) | 8 GiB servers (11776 MiB) | 2 GiB servers (5632 MiB) |
|---|---|---|---|---|
| The host at home | 64 GiB | 4 (E, D10.4) | 4 | 4 |
| The host abroad | 32 GiB | 2 | 2 | 4 |

The figures of the host abroad follow from the claims and are not measured there.

The nightly full matrix runs on the host at home (`docs/PROCESS.md` sec. 4).

## 2. Debian 13

Install Debian 13 amd64 from Debian's own netinst, its checksum checked against Debian's
signed `SHA256SUMS`. In the installer: the host name as `docs/PROCESS.md` sec. 4 names the
host; the owner's own account first, then the build user `zethro`; no desktop task is
needed, `SSH server` and `standard system utilities` are; `/store` its own ext4 file
system.

```
$ hostnamectl --static               # the name of PROCESS.md sec. 4
$ findmnt -no FSTYPE /store          # ext4
```

## 3. Packages

The packages of `docs/BUILD.md` sec. 1, `busybox` for the rehearsal's test server
(`docs/RELEASING.md` sec. 4), Incus for the Zethro Core, and the Core's three development
packages (administrator guide, the build machine):

```
# apt-get install qemu-system-x86 qemu-utils ovmf openssh-client librsvg2-2 libcairo2 \
      util-linux shellcheck gpgv debian-keyring xorriso debconf curl dpkg gnupg apt sqv \
      git busybox incus uidmap libseccomp-dev libnftables-dev libcurl4-openssl-dev
$ dpkg-query -W qemu-system-x86 ovmf gnupg busybox incus
```

## 4. Zig

Zig 0.17.0 from its archive, the digest of `docs/BUILD.md` sec. 1 checked before unpacking:

```
# cd /opt
# curl -fsSLO https://ziglang.org/download/0.17.0/zig-x86_64-linux-0.17.0.tar.xz
# sum=1cbe9df9f27e6b78d14ccbca43b6703a404ef79ef1c463de901d7f088d4e2026
# echo "$sum  zig-x86_64-linux-0.17.0.tar.xz" | sha256sum -c
# tar -xJf zig-x86_64-linux-0.17.0.tar.xz && mv zig-x86_64-linux-0.17.0 zig-0.17.0
# ln -sfn zig-0.17.0 zig && rm zig-x86_64-linux-0.17.0.tar.xz
$ /opt/zig/zig version               # 0.17.0
```

## 5. The build user's groups

`zethro` may open `/dev/kvm`, reach Incus through its restricted socket, and share the
release handover with the signers:

```
# groupadd zrelease
# adduser zethro kvm && adduser zethro incus && adduser zethro zrelease
# adduser <the owner's account> zrelease
$ id -nG                             # as zethro, after a new login: ... kvm incus zrelease
```

A group added to a user reaches only the sessions that start after it: a shell, a terminal
multiplexer or a service started before keeps its old groups, and `id zethro` then shows a
group that `id -nG` lacks. Log out and in, or run one command in the group with `sg
zrelease -c '<command>'` (E, D10.3).

Never `incus-admin`: its socket is root on the machine (administrator guide).

## 6. `/store`

```
# install -d -o zethro -g zethro -m 0755 /store/zethro /store/zethro/cache
# install -d -o zethro -g zethro -m 0700 /store/zethro/cache/run
# install -d -o zethro -g zrelease -m 2775 /store/zethro/release
# opts=size=32g,mode=0700,uid=zethro,gid=zethro
# echo "tmpfs  /store/zethro/cache/run  tmpfs  $opts  0  0" >> /etc/fstab
# systemctl daemon-reload && mount /store/zethro/cache/run
$ df -h /store/zethro/cache/run      # tmpfs 32G
$ ls -ld /store/zethro/release       # drwxrwsr-x zethro zrelease
```

| Directory | Holds |
|---|---|
| `/store/zethro/cache` | Downloads, images, the pool, the previous release, the test key (`-Dcache`) |
| `/store/zethro/cache/run` | The cells' disks, a tmpfs, empty after each boot (09-testing MX-03) |
| `/store/zethro/release` | The release key's public half `zethro-release.asc`, and each version's signing request (08-pipeline RL-11) |
| `/store/zethro/rehearsal` | The rehearsal's key, document root and handover, made when a rehearsal needs them |

The tmpfs's size is a ceiling, not a reservation: the build runner keeps the cells' claims,
their disks among them, within the machine's memory (MX-07), so the same line serves both
twins.

The release directory's setgid bit must be set by root, as above, or by a member of
`zrelease` in a session that has the group: a `chmod` by its owner from a session without
the group silently drops the bit, and directories made below it then take the owner's group,
which the signer can neither read nor write (E, D10.3).

The project owner places the release key's public half: `/store/zethro/release/
zethro-release.asc`, readable by `zethro`. The secret key stays in the owner's keyring and
never comes onto this user (08-pipeline PB-04).

## 7. Git and the repository

As `zethro`:

```
$ ssh-keygen -t ed25519 -C zethro.nest@gmail.com      # its public half added to GitHub
$ git config --global user.name Geo
$ git config --global user.email zethro.nest@gmail.com
$ git config --global init.defaultBranch main
$ git clone git@github.com:zethro-os/zethro-os.git ~/zethro-os
```

Then the commit-msg hook of `docs/PROCESS.md` rule 15 in `~/zethro-os/.git/hooks/commit-msg`,
mode 0755, the same file on both twins: it closes every message with the project trailer
`Authored-By: Geo & team` and removes other authorship trailers. The hook is not tracked
by git; copy it from the other twin.

## 8. The nightly matrix

The units of `conf/host/`, as the administrator guide's section "The nightly matrix" says,
on the host that runs it (`docs/PROCESS.md` sec. 4):

```
$ git clone --branch main git@github.com:zethro-os/zethro-os.git /store/zethro/nightly
# cp /store/zethro/nightly/conf/host/zethro-matrix.* /etc/systemd/system/
# systemctl daemon-reload && systemctl enable --now zethro-matrix.timer
$ systemctl list-timers zethro-matrix.timer          # the next run at 01:00
```

## 9. The check

As `zethro`, in `~/zethro-os`:

```
$ zig build check -Dcache=/store/zethro/cache        # 74 of 74 steps, the quick matrix
$ zig build repo -Drelease-key=/store/zethro/release/zethro-release.asc
$ zig build matrix -Dcache=/store/zethro/cache \
    -Drelease-key=/store/zethro/release/zethro-release.asc     # the full matrix, once
```

The first `check` fetches the netinst and the pool into the cache and builds the previous
release on the first `matrix`; later runs take them from the cache. The host is a builder
when `check` passes; a twin is a twin when both pass on the same commit.

## 10. What the build machine taught

| Seen | So |
|---|---|
| gpg-agent's socket lives in the GnuPG home; the build refuses a key home longer than 87 bytes, and gpg cannot reach an agent from a deeper one (E, D07.1, D10.3) | GnuPG homes under `/store`, short; the build checks the public half without an agent (PB-04) |
| `/tmp` is emptied at each boot (E, D10.2) | Nothing that must outlive a reboot lives there; the cache, the keys and the rehearsal are on `/store` |
| A running session keeps its groups (E, D10.3) | A new login after every `adduser`; `sg` for one command |
| A `chmod` by a non-member drops setgid (E, D10.3) | Root sets the handover's mode (sec. 6) |
| A test server started before its document root was replaced serves the removed directory (E, D10.2) | Prepare the document root, then start `busybox httpd` |
| `gpg --dearmor <file>` writes `<file>.gpg` beside its input (E, D10.3) | The build dearmors to standard output; nothing is written beside the owner's key |
| Four cells at once on 28 threads took 46 minutes for the full matrix, each cell's time within 9 s of three at once (E, D10.4) | Cells claim memory; the 32 GiB twin runs fewer at once and takes longer, with the same verdicts |
| A cell's matrix run is long; a polling loop hides its failures (decision of the project owner) | Cells run in the foreground; the report is `zig-out/matrix/report.md` |
