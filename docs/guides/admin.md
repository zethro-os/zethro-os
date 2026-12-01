# Administrator guide

The network, the updates, the security options, what the Zethro Core needs, the nightly
matrix of the build machine, and how to relax a hardening setting (R-DOC-03).

## Relaxing a hardening setting

Zethro OS ships closed and opens deliberately (07-security). Every setting of 07-security
sec. 4 lives in its own file, so one can be relaxed without touching the others; this page
says how, setting by setting (HD-02). Never edit a file that starts with `# Managed by
zethro-setup`: the next run of `zethro-setup` puts it back. Add the file named here instead;
`zethro-doctor` then reports the setting as changed, which is the point: the change is
visible.

## Kernel and network settings

The files are `/etc/sysctl.d/50-zethro-kernel.conf` and `50-zethro-net.conf`. A file that
sorts later wins:

```
# /etc/sysctl.d/90-local-ptrace.conf: let debuggers attach to any process of the same user
kernel.yama.ptrace_scope = 0
```

Apply it with `sudo systemctl restart systemd-sysctl` and check it with `sysctl -n
kernel.yama.ptrace_scope`. The same way, `kernel.sysrq = 176` gives back the SysRq keys for
sync, remount read-only and reboot. `kernel.kexec_load_disabled = 1` cannot be undone on a running
system: set it to 0 in such a file and reboot.

## Kernel modules

`/etc/modprobe.d/zethro-blacklist.conf` refuses twelve modules, FireWire among them. To allow
one, for example the UDF file system of a DVD:

```
# /etc/modprobe.d/90-local-udf.conf
install udf /sbin/modprobe --ignore-install udf
```

`sudo modprobe udf` then loads it. A FireWire device needs `firewire-ohci` allowed, and a
FireWire disk `firewire-sbp2` too, each in such a file.

## Core dumps

`/etc/systemd/coredump.conf.d/zethro.conf` keeps none, `/etc/security/limits.d/50-zethro-core.conf`
and a line at the end of `/etc/security/limits.conf` allow none. For one debugging session:

```
# /etc/systemd/coredump.conf.d/90-local.conf
[Coredump]
Storage=external
ProcessSizeMax=2G
```

and `ulimit -c unlimited` in the shell, after a line `*  hard  core  unlimited` in
`/etc/security/limits.d/90-local-core.conf` and a new login. `zethro-doctor` then reports
the limit as failed (R-SEC-11), until the file is gone.

## Mounts

`/tmp` is `noexec`, from `/etc/systemd/system/tmp.mount.d/zethro.conf`. To run programs from
it again:

```
# /etc/systemd/system/tmp.mount.d/90-local.conf
[Mount]
Options=mode=1777,strictatime,nosuid,nodev,size=50%%,nr_inodes=1m
```

then `sudo systemctl daemon-reload` and a reboot. `/dev/shm` and `/proc` take their options
from the block of `/etc/fstab` after the line `# zethro-setup 07-security HD-07`, which
`zethro-setup` writes back on every run. To let a user see every process, add the user to
the group `proc` (`sudo usermod --append --groups proc <name>`, then a new login); the
administrators are members already.

## sudo

`/etc/sudoers.d/10-zethro` sets five minutes of cached credentials, a pseudo-terminal, a log
in `/var/log/sudo.log` and three tries. A later file wins; always write it with `visudo`:

```
$ sudo visudo -f /etc/sudoers.d/90-local
Defaults timestamp_timeout=15
```

## Passwords and logins

The minimum length is in `/etc/security/pwquality.conf.d/50-zethro.conf`; a later file
there wins. The lock after five failed logins and the umask 027 are `pam-auth-update`
profiles:

```
$ sudo pam-auth-update --disable zethro-faillock zethro-faillock-preauth
$ sudo pam-auth-update --disable zethro-umask
```

`sudo faillock --user <name> --reset` unlocks an account at once.

## Services

The masked services of 07-security sec. 4 come back with, for example:

```
$ sudo systemctl unmask cups.service cups.socket cups.path
$ sudo systemctl enable --now cups.socket
```

## SSH

The limits of the server live in `/etc/ssh/sshd_config.d/10-zethro.conf`, which reads
`/etc/zethro/local/10-zethro.conf` first; sshd keeps the first value it reads, so a line in
the local file wins (06-network SS-04). To forward ports and X11 again, and to open more
than two sessions over one connection:

```
# /etc/zethro/local/10-zethro.conf
AllowTcpForwarding yes
X11Forwarding yes
MaxSessions 10
```

then `sudo sshd -t && sudo systemctl reload ssh`.

On the server, fail2ban bans an address for an hour after five failed logins within ten
minutes, from `/etc/fail2ban/jail.d/zethro.conf`. A file that sorts later wins:

```
# /etc/fail2ban/jail.d/zz-local.conf
[sshd]
maxretry = 10
```

then `sudo systemctl reload fail2ban` and `sudo fail2ban-client get sshd maxretry`.

## Accounting

`acct` records every process and `sysstat` collects every ten minutes. To stop both:

```
$ sudo systemctl disable --now acct.service sysstat-collect.timer
```

`zethro-setup` leaves both units as they are; `zethro-doctor` reports them as changed.

## Firewall

Opening a port is one line in `/etc/zethro/local/nftables.conf` (07-security FW-01):

```
add rule inet zethro local tcp dport 80 accept
```

then `sudo systemctl reload nftables`.

## Security options

Three options go further than the baseline (R-SEC-10, 07-security HD-04): USBGuard, auditd
with a baseline rule set, and on the server the strict profile. The installer does not ask
for them, so every install keeps its six questions (03-installer IN-14). An option is one line in
`/etc/zethro/options`, then a run of stage 2:

```
# /etc/zethro/options
usbguard
auditd
strict
```

then `sudo zethro-setup`. A name taken out of the file is undone by the next run: its files
go, and its package is purged. The doctor checks each option the file names.

**USBGuard.** Debian's package allows the USB devices present when it is installed and
blocks any other until an administrator allows it. To see and allow a new one:

```
$ sudo usbguard list-devices --blocked
$ sudo usbguard allow-device --permanent <number>
```

**auditd.** The baseline rules, `/etc/audit/rules.d/50-zethro.rules`, record changes to the
accounts, sudo, SSH's server, the firewall and `/etc/zethro/`, kernel modules, the clock,
mounts by a user, and programs a user runs as root, each under a key (HD-15). Search by key,
for example `sudo ausearch -k zethro-sudo`. Further rules go in a file of their own in
`/etc/audit/rules.d/`, then `sudo augenrules --load`.

**The strict profile** (server). SSH is off and masked, nothing listens on port 22, and
nothing leaves the machine but the updates (HTTP and HTTPS of apt's downloader and of root),
name lookups and the time (HD-16). Administer it at its console. Leaving the profile is
taking `strict` out of `/etc/zethro/options` and running `sudo zethro-setup` at the console:
SSH comes back as 06-network has it.

## What the Zethro Core needs

The server provides what the Zethro Core needs, and the doctor checks it under R-RT-01:
cgroups v2, Landlock, seccomp, user namespaces, nftables, the eBPF tool `bpftool` with the
kernel's types, and AppArmor. eBPF is for root alone, since unprivileged BPF stays off
(`kernel.unprivileged_bpf_disabled = 1`). `bpftrace` is not installed, for its size (02-base
PK-20); `sudo apt install bpftrace` brings it from Debian. A kernel with sched_ext comes with
the tuned kernels of release 2.0 (R-RT-02).

## The build machine

This section and the next are for the machine that builds Zethro OS, not for an installed
system. Each item is done once, as root, and checked as the `zethro` user that builds. The
whole procedure, from a bare Debian 13, is `docs/guides/host.md` in the repository.

The cells' disks. The matrix's tmpfs, 32 GiB for four cells at once (09-testing MX-07), as
the line of `tests/matrix/README.md` in `/etc/fstab`; `df -h /store/zethro/cache/run` shows
`tmpfs` and `32G`.

Incus, with the restricted socket. `zethro` is in the group `incus`, never `incus-admin`:
`incus` reaches the daemon through `/var/lib/incus/unix.socket.user`, which `incus-user`
serves, and works in a project of its own, `user-<uid>`, restricted to that user's id map,
its own bridge and disks below its home; the full socket, `/var/lib/incus/unix.socket`, is
`incus-admin`'s, which would give root on the machine.

```
$ sudo apt-get install incus uidmap
$ sudo adduser zethro incus
$ incus project list            # as zethro, after a new login: user-<uid> (current)
```

The development packages. The headers of seccomp, nftables and libcurl, for the Zethro Core
that is built and tried on this machine (R-RT-01):

```
$ sudo apt-get install libseccomp-dev libnftables-dev libcurl4-openssl-dev
```

The release handover. The release key stays in the project owner's keyring; the build
leaves the files to sign in `/store/zethro/release/<version>/` and the owner signs them in
their own session (08-pipeline RL-11). The directory belongs to the build user and a group
of the build user and the signers, setgid, so each version's `request/` and `signed/` are
the group's; the release key's public half lies beside them:

```
$ sudo groupadd zrelease
$ sudo adduser zethro zrelease && sudo adduser <signer> zrelease
$ sudo install -d -o zethro -g zrelease -m 2775 /store/zethro/release
$ ls -ld /store/zethro/release            # drwxrwsr-x zethro zrelease
```

The nightly timer. The units of the next section, installed and enabled; then
`systemctl list-timers zethro-matrix.timer` names the next run at 01:00, and the morning
after, `journalctl -u zethro-matrix.service` its result.

## The nightly matrix (build machine)

The full QEMU matrix (09-testing MX-15) runs each night from two units in `conf/host/`, which the
administrator installs and enables; nothing in the repository enables them. The service runs
as `zethro` in a clone kept for it, `/store/zethro/nightly`, brings it up to date with
`git checkout main` and `git pull --ff-only`, looks for a Debian point release with `zig
build point-release`, which pins a new one on the branch `dev/point-<major>.<minor>` and
pushes it (`docs/RELEASING.md`), then runs `zig build matrix -Dcache=/store/zethro/cache`
on what it has; the report is `zig-out/matrix/report.md` in that clone, and the unit fails
when a cell failed. The push needs the clone's `origin` to accept the `zethro` user's
pushes; without that, a night that finds a point release fails at the push, before the
matrix. The cache's
`run` directory must be the tmpfs of `tests/matrix/README.md`.

```
$ git clone --branch main <repository> /store/zethro/nightly
$ sudo cp conf/host/zethro-matrix.service conf/host/zethro-matrix.timer /etc/systemd/system/
$ sudo systemctl daemon-reload
$ sudo systemctl enable --now zethro-matrix.timer
```

The timer starts the run at 01:00, and at the next boot after a night the machine was off.
Another clone or cache goes in a drop-in, for example
`sudo systemctl edit zethro-matrix.service`:

```
[Service]
WorkingDirectory=/srv/zethro-nightly
ExecStart=
ExecStart=/opt/zig/zig build matrix -Dcache=/srv/zethro-cache
```

`systemctl status zethro-matrix.service` and `journalctl -u zethro-matrix.service` show the
last run; `systemctl list-timers zethro-matrix.timer` the next.

## Network

The network is set in netplan (06-network). `/etc/netplan/zethro.yaml`, which
`zethro-setup` writes, takes every Ethernet interface by DHCP; a file of your own sorts
before it and wins. A static address on the interface `enp1s0`, for example:

```
# /etc/netplan/50-local.yaml
network:
  version: 2
  ethernets:
    enp1s0:
      dhcp4: false
      addresses: [192.168.1.20/24]
      routes:
        - to: default
          via: 192.168.1.1
      nameservers:
        addresses: [192.168.1.1]
```

then:

```
$ sudo chmod 600 /etc/netplan/50-local.yaml
$ sudo netplan try
```

`netplan try` applies the change and takes it back after two minutes unless you confirm it,
so a mistake cannot lock you out of a remote machine (NP-02). A file with an error is
refused with its line, and the running configuration stays.

## Updates

`zethro-update` is the only updater: nothing installs updates by itself, and Debian's own
timers (`apt-daily`) are masked. Run it to install Debian's security updates and to move the
system to the current Zethro release:

```
$ sudo zethro-update
```

It verifies the `zethro` repository's signature before it installs anything, keeps the
versions it replaces, runs stage 2 and the doctor, and prints the release it reached. To go
back to the Zethro packages it replaced:

```
$ sudo zethro-update --undo
```

## Help

Write to `support_os@zethro.pro` with the release (`cat /etc/zethro/release`), the edition
and the doctor's failing lines (`sudo zethro-doctor`). A weakness goes to
`security@zethro.pro` instead (`SECURITY.md`).
