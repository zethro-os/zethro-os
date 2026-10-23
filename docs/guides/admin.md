# Administrator guide: relaxing a hardening setting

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
allows none. For one debugging session:

```
# /etc/systemd/coredump.conf.d/90-local.conf
[Coredump]
Storage=external
ProcessSizeMax=2G
```

and `ulimit -c unlimited` in the shell, after a line `*  hard  core  unlimited` in
`/etc/security/limits.d/90-local-core.conf` and a new login.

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
