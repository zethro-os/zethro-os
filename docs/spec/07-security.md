# 07 Security

Specification chapter 7. Revision 24, 2026-11-16. Depends on: 01-overview, 02-base, 06-network.

Principles, from FreeBSD's practice and the hardening guides of the security-oriented
distributions: ship closed and open deliberately; one place for each setting; every setting
has a test and a documented way to relax it; measure with an audit tool and publish the
score; never silently weaker.

## 1. Threat model of release 1.0

| Protected against | By |
|---|---|
| Network attack on a fresh install | Nothing listens on a non-loopback address but SSH (D-07); keys only; firewall closed; modern algorithms |
| Known vulnerabilities in packages | Debian security updates installed when a person runs `zethro-update` (sec. 3, UP-01); nothing installs them by itself, and the doctor does not report how long ago the last update ran |
| Privilege escalation by a compromised program | AppArmor, hardened kernel settings, no setuid beyond Debian's minimum, ptrace restricted |
| Data on a lost machine | Full-disk encryption offered by the installer; the doctor proves that the first encrypted device below `/` is LUKS2 (R-INST-05). Swap outside it, a second physical volume of the volume group and `/boot`, which is never encrypted, are not checked |
| Boot tampering | Secure Boot with Debian's signed shim, GRUB and kernel, where the firmware has it on; the doctor reads the one state line of `mokutil` (HD-10). `/boot` and the EFI system partition are not encrypted and the initramfs and `grub.cfg` are not signed, so a changed initramfs is not detected; no GRUB password is set (sec. 4.1, BOOT-5122); kernel lockdown is neither set nor read by Zethro |
| Supply chain of the Zethro parts | Signed repository and images; pinned upstream archives by checksum |

Not protected against: a local user with physical access to an unencrypted machine; a
compromised Debian mirror beyond what apt's signatures catch; hardware side channels beyond
the kernel's mitigations.

## 2. Firewall

nftables, `/etc/nftables.d/zethro.nft` written by `zethro-setup`, validated with `nft -c`, in
one table `inet zethro`; the input chain jumps to the chain `ssh`, which accepts SSH, and to
the chain `local` before it logs and drops, and `local` takes its rules from
`/etc/zethro/local/nftables*.conf` when such a file exists. The managed file includes
`/etc/nftables.d/zethro-strict*.nft` before the local files: the strict profile's file of
HD-16, present only when that option is chosen (from D10.1).
Debian's `/etc/nftables.conf` stays as the package ships it (STANDARD CF-04): the drop-in
`/etc/systemd/system/nftables.service.d/zethro.conf` clears `ExecStart` and `ExecReload` of
`nftables.service` and sets both to `nft -f /etc/nftables.d/zethro.nft`.

| Chain | Policy | Rules |
|---|---|---|
| input | drop | accept established and related; accept loopback; accept ICMP and ICMPv6 essentials (echo, destination unreachable, time exceeded, packet too big, neighbour discovery) rate-limited to 10 per second per type, globally, not per source; accept DHCPv6 replies (UDP from port 547 to port 546, from a link-local address); TCP 22 accepted in the chain `ssh`; log dropped at 5 per minute with the prefix `zethro-drop`; everything else dropped |
| forward | drop | - |
| output | accept | - |

| # | Rule |
|---|---|
| FW-01 | Opening a port is one line in `/etc/zethro/local/nftables.conf`, included by the managed file, of the form `add rule inet zethro local tcp dport 80 accept`; the administrator guide shows the pattern for a web server. |
| FW-02 | The desktop edition keeps the same rules; applications that need inbound ports (file sharing, games) are documented with their one line. |
| FW-03 | The doctor checks that the ruleset loaded equals the managed file loaded in an empty network namespace with the files it includes, the local ones and any `zethro-strict*.nft`, and that `ufw` and `firewalld` are not installed. What the included files hold is therefore accepted as it is and no line names it; a table another tool added through nftables fails the comparison, rules in iptables' own tables are not listed, and the doctor does not read whether `nftables.service` is enabled, which the step `security` does (S-01, security review before 1.0.2). |
| FW-04 | Packet too big and DHCPv6 replies are accepted on both editions: without the first, path MTU discovery fails on IPv6, where routers never fragment; the second answers a DHCPv6 request sent to a multicast address, which connection tracking does not match. |

## 3. Updates

| ID | Rule |
|---|---|
| UP-01 | `zethro-update` is the only updater (decision of the project owner, D10.16; finding H-29 of the test host: two updaters, Debian's and Zethro's, on one system). `unattended-upgrades` is on neither edition's list (02-base PK-11), `apt-daily.timer` and `apt-daily-upgrade.timer` are masked on both (sec. 4 Services), and the managed file of 1.0 and 1.0.1, `/etc/apt/apt.conf.d/52-zethro-unattended-upgrades`, is removed by the step `security`; an upgraded system purges the package at its next run (03-installer ST-12). Security updates reach a system when the person runs `zethro-update`; nothing installs them by itself. The doctor (R-SEC-03) fails when `unattended-upgrades` is installed, when either timer is not masked or when `zethro-update` is missing. R-SEC-03 asks for automatic daily installation: the project owner's decision stands against it, and the requirement is the owner's to amend (builder decision, owner to confirm). |
| UP-02 | `needrestart` in list mode; a reboot notice in the shell login message when a kernel update waits, never a forced reboot (R-SEC-03). The shell login message compares the running kernel with the newest one in `/boot`. The desktop panel's notice, a generic monitor in the top bar that ran `zethro-doctor --reboot-notice` (D05.1; decision of the project owner, D03.1), is removed from D10.12 (item 10, decision of the project owner; E, the test host: the item showed `XXX`): the panel carries no such item and the notice stays in the shell login message and in `zethro-doctor --reboot-notice`, which prints the same sentence under the same test and nothing otherwise. |

## 4. Hardening settings

Applied by `zethro-setup` step `security`, each in its own file so that one can be relaxed
without touching the others; verified by the doctor and by Lynis.

| Area | Setting | File |
|---|---|---|
| Kernel | `kernel.kptr_restrict=2`, `kernel.dmesg_restrict=1`, `kernel.yama.ptrace_scope=1`, `kernel.unprivileged_bpf_disabled=1`, `net.core.bpf_jit_harden=2`, `kernel.kexec_load_disabled=1`, `kernel.sysrq=0`, `kernel.core_uses_pid=1`, `dev.tty.ldisc_autoload=0`, `fs.protected_hardlinks=1`, `fs.protected_symlinks=1`, `fs.protected_fifos=2`, `fs.protected_regular=2`, `fs.suid_dumpable=0`, `kernel.randomize_va_space=2`, `kernel.printk=3 4 1 3` (D10.12 item 4) | `/etc/sysctl.d/50-zethro-kernel.conf` |
| Network | `net.ipv4.conf.all.rp_filter=1`, `net.ipv4.conf.all.accept_redirects=0`, `send_redirects=0`, `accept_source_route=0`, `log_martians=1`; `net.ipv4.tcp_syncookies=1`; `net.ipv6.conf.all.accept_redirects=0`; router advertisements stay the kernel's default, accepted, and a server with a fixed address turns them off in its netplan file (06-network) | `/etc/sysctl.d/50-zethro-net.conf` |
| Modules | Blacklist of unused network protocols (dccp, sctp, rds, tipc) and rare file systems (cramfs, freevxfs, jffs2, hfs, hfsplus, udf); FireWire, the controller and its storage (firewire-ohci, firewire-sbp2), so no FireWire device works until relaxed; `install <module> /bin/false` | `/etc/modprobe.d/zethro-blacklist.conf` |
| Core dumps | `Storage=none` in `coredump.conf`, which takes effect only where `systemd-coredump` is installed, and it is on neither list; the kernel's `core_pattern` is not set; `* hard core 0` in `limits.d`; `* - core 0` in `limits.conf` (HD-19) | `/etc/systemd/coredump.conf.d/zethro.conf`, `/etc/security/limits.d/50-zethro-core.conf`, `/etc/security/limits.conf` |
| Mounts | `/tmp` as tmpfs with `nosuid,nodev,noexec`; `/dev/shm` `nosuid,nodev,noexec`; `/proc` with `hidepid=2` on both editions and a `proc` group for the administrator | `/etc/systemd/system/tmp.mount.d/zethro.conf`; two lines of `/etc/fstab` (HD-07) |
| sudo | `Defaults timestamp_timeout=5, use_pty, logfile=/var/log/sudo.log, passwd_tries=3`; `%sudo ALL=(ALL:ALL) ALL` | `/etc/sudoers.d/10-zethro` |
| Login | `pam_pwquality` minimum 12 characters, for a password set on the installed system: the password of question 3 is taken by Debian's installer, before this file exists; `pam_faillock` 5 attempts, locked 10 minutes, the window in which they count the module's default; umask 027; `libpam-tmpdir`, which no check reads | `/etc/security/pwquality.conf.d/50-zethro.conf`; the profiles `/usr/share/pam-configs/zethro-faillock`, `zethro-faillock-preauth` and `zethro-umask`, enabled by `pam-auth-update` (HD-08) |
| AppArmor | Enforced; the profiles the installed packages ship, in the mode Debian ships them; `apparmor-profiles` is not installed (HD-11); Firefox under Debian's own profile (HD-09) | `/etc/apparmor.d/` as Debian ships, plus `zethro-doctor` verification |
| Services | Masked: `avahi-daemon` (service and socket), `cups` (service, socket and path) and `bluetooth` on the server; `rpcbind` (service and socket) and `nfs-common` on both editions, and apt's `apt-daily.timer` and `apt-daily-upgrade.timer` on both (sec. 3, UP-01); the desktop keeps avahi and bluetooth enabled as Debian ships them, except Blueman's mechanism, which is disabled at boot and started on demand (HD-18), and keeps cups off until its user turns it on (HD-21) | `systemctl mask`, and `systemctl disable` for the mechanism, by `zethro-setup` |
| Accounting | Process accounting by `acct`, enabled as Debian ships it; `sysstat` collecting every ten minutes, enabled through its own debconf question `sysstat/enable`, which the package's maintainer script writes into `/etc/default/sysstat` (HD-12) | `/etc/zethro/debconf-selections`, given to debconf by `zethro-setup` step `apt` |
| Package tools | `apt-listchanges` (news of an upgrade) as Debian ships it | - |
| Secure Boot | Debian's shim and signed kernel; the doctor reports `SecureBoot enabled` from `mokutil` | - |
| Entropy | `rng-tools` not needed on 6.12; no check | - |

| # | Rule |
|---|---|
| HD-01 | Every setting above has a test in the matrix (09-testing) that reads it back on a fresh install. |
| HD-02 | Every setting has a relax instruction in the administrator guide: which file to add under `/etc/zethro/local/` or `/etc/sysctl.d/` with a later sort order. |
| HD-03 | A Lynis run is part of the matrix; the hardening index must be at least 80; every warning Lynis reports is either fixed or listed in `tests/lynis-accepted.list` with a one-line reason (R-SEC-06). |
| HD-04 | The options of R-SEC-10 at 1.0, preseeded at install (03-installer IN-14) or later by a line in `/etc/zethro/options` and a run of `zethro-setup` (03 ST-16; decision of the project owner, D10): `usbguard`, USBGuard with the devices present when it is installed as Debian's package writes the policy; `auditd`, auditd with the baseline rules of HD-15; and on the server `strict`, the strict profile of HD-16: no SSH, no outbound connection but the updates and what they need. Until D10.1 the rule named `zethro-setup --profile strict`; the options file takes its place, so the tool keeps one option and no profile switch (ST-04). |
| HD-05 | The desktop edition never asks the user a security question it can answer itself; the only visible effects are the key-only SSH note in the installer and the reboot notice. |
| HD-06 | The sysctl files are read back by `sysctl -n` for every key; they take effect through `systemd-sysctl.service`, restarted after a change. `kernel.kexec_load_disabled=1` cannot be undone until the next boot; its relax instruction says so. |
| HD-07 | `/dev/shm` and `/proc` are mounted by systemd before any unit, and only `/etc/fstab` gives them other options, through `systemd-remount-fs.service` (V, `systemd-remount-fs.service(8)`, systemd 257). `/etc/fstab` belongs to no package: the installer writes it; `zethro-setup` keeps two lines of it, after a comment that names this rule, checked with `findmnt --verify --tab-file` before the file is replaced. `/tmp` takes its options from a drop-in for Debian's `tmp.mount` (V, systemd 257.7-1: `mode=1777,strictatime,nosuid,nodev,size=50%,nr_inodes=1m`), which adds `noexec`. `hidepid=2` uses the group `proc` (`gid=`), of which the administrators and, on the desktop, `polkitd` are members, so that polkit still sees the processes it authorises. |
| HD-08 | Debian ships `pam_faillock.so`, `pam_umask.so` and `faillock.conf` but no `pam-auth-update` profile for them (V, libpam-modules 1.7.0-5, libpam-runtime 1.7.0-5); Zethro adds the profiles beside Debian's in `/usr/share/pam-configs/` and enables them with `pam-auth-update --enable`, which writes `/etc/pam.d/common-*` as Debian intends. The faillock limits are module arguments, so Debian's `faillock.conf` stays as shipped. `libpam-pwquality` ships its own profile; its minimum length comes from a `pwquality.conf.d` file. |
| HD-09 | Debian's AppArmor profile for Firefox, `/etc/apparmor.d/firefox` of apparmor 4.1.0-1, is `flags=(unconfined)` by design: it only grants the user namespaces Firefox needs (V). No enforcing Firefox profile exists in Debian 13; the doctor fails when a profile outside the 23 of sec. 4.1 is in complain mode, when no profile is enforced, and on the desktop when Firefox's is not loaded; a profile disabled or not loaded is not seen (S-01, security review before 1.0.2). |
| HD-10 | The doctor reports `SecureBoot enabled` from `mokutil --sb-state` on UEFI and nothing on BIOS. |
| HD-11 | `apparmor-profiles` is not installed: it is Debian's set of extra, experimental profiles, 44 of which load in complain mode (E, D05.1), which R-SEC-02 forbids. Every package's own profile stays, in the mode its package ships. |
| HD-12 | Debian's `/etc/default/sysstat` is written by the package from its debconf answer (V, sysstat 12.7.5-2 `postinst`, through `ucf`), and once the file exists the package's `config` script takes the answer from it (V, `config`; E, D05.1: a later `dpkg-reconfigure` left it `false`). So the `apt` step of `zethro-setup` gives the answers of `/etc/zethro/debconf-selections` to `debconf-set-selections` before it installs anything (03-installer ST-09), and no Debian-owned file is edited (STANDARD CF-04). An administrator's later answer stays; the doctor reports it. From D07.1 stage 1 installs `sysstat` from the image's pool (03-installer IN-07), before `zethro-setup` runs, so the product preseed gives the same answer, `sysstat sysstat/enable boolean true`, which the installer hands to the package's maintainer script (E, D07.1: without it both quick cells failed `sysstat does not collect`). |
| HD-13 | The server's sshd jail of fail2ban takes the limits of 06-network SS-06, `maxretry = 5`, `findtime = 10m`, `bantime = 1h`, from `/etc/fail2ban/jail.d/zethro.conf`, which fail2ban reads after Debian's `jail.conf` and `jail.d/defaults-debian.conf`; Debian's files stay as shipped (CF-04). The doctor reads the three values back with `fail2ban-client get sshd`. |
| HD-14 | Every Lynis suggestion that is not taken is listed in sec. 4.1 with its reason. |
| HD-15 | The baseline rules of the option `auditd`, `/etc/audit/rules.d/50-zethro.rules`, each with a key `zethro-<area>`, for both architectures a 64-bit kernel runs: writes to the account files (`/etc/passwd`, `group`, `shadow`, `gshadow`; `zethro-identity`), to sudo's files (`/etc/sudoers`, `/etc/sudoers.d/`; `zethro-sudo`), to SSH's server configuration (`zethro-ssh`), to the firewall's files (`/etc/nftables.d/`; `zethro-firewall`) and to Zethro's (`/etc/zethro/`; `zethro-config`); kernel modules loaded or removed (`init_module`, `finit_module`, `delete_module`; `zethro-modules`); the clock set (`clock_settime`, `settimeofday`, writes to `/etc/localtime`; `zethro-time`), not `adjtimex`, which timesyncd calls at every adjustment; mounts by a user (`mount`, `umount2` with `auid>=1000`; `zethro-mount`); and programs a user runs as root (`execve` with `euid=0`, `auid>=1000`; `zethro-root`). Debian's `audit.rules` and `auditd.conf` stay as shipped (CF-04); auditd listens on no port (V, auditd 4.0.2-2+deb13u1: `auditd.conf` names no `tcp_listen_port`). |
| HD-16 | The strict profile of the option `strict`, server only, `/etc/nftables.d/zethro-strict.nft`: the chain `ssh` emptied, so nothing is accepted on port 22, and a second output chain, `strict_output`, policy drop, which accepts established and related traffic, loopback, DHCP and DHCPv6 requests, IPv6 neighbour discovery and MLD reports, DNS of `systemd-resolve` (UDP 53, TCP 53 and 853), the time of `systemd-timesync` (UDP 123), and HTTP and HTTPS (TCP 80, 443) of `_apt`, which downloads for apt, and of `root`, whose `zethro-setup` fetches the upstream archives of 02-base UP-01; the rest logged at 5 per minute with the prefix `zethro-drop-out` and dropped. A packet leaves only when every output chain accepts it, so the default output chain stays as it is. `ssh.service` and `ssh.socket` are masked as well (03 ST-16). A user's program reaches no address itself; it still asks the local resolver, which the rules let out on ports 53 and 853, so names, and what is put into them, leave. Root's program reaches any address on the update ports (builder decision, D10.1, owner to confirm: the mirrors are a CDN whose addresses change, so the rule names the users and ports, not addresses). |
| HD-17 | Nothing of the kernel or the firewall is printed on the console of a running system (decision of the project owner, D10.12 item 4; E, the test host: boot lines and `zethro-drop` lines on the console at the first boot and after). The console's level is 3 from the first line, `loglevel=3` on the kernel command line (03-installer ST-15) and `kernel.printk=3 4 1 3` (sec. 4, HD-06), so only errors reach it; the drops of the ruleset (sec. 2) are `log prefix "zethro-drop "` at 5 a minute, which the journal keeps (`journalctl -k`) and no console shows. |
| HD-18 | Blueman's mechanism, `blueman-mechanism.service`, is disabled at boot on the desktop and left to the bus activation of its D-Bus file (decision of the project owner, D10.16, finding H-27; 04-desktop LY-07). The step `security` disables it, never masks it, and `zethro-doctor` (R-SEC-04) fails when any unit of Blueman is enabled at boot or when the mechanism is not `disabled`. `bluetooth.service` stays as Debian ships it: it is wanted by `bluetooth.target`, which an adapter pulls in, not by a boot target (builder decision, owner to confirm). |
| HD-19 | The hard core limit is zero for every login (R-SEC-11; decision of the project owner, D10.21). `pam_limits` reads `limits.conf`, then `limits.d` in name order, so systemd's `10-coredump-debian.conf` (`* hard core infinity`) comes before `50-zethro-core.conf`, the last by name of the files the packages ship, and a local `90-local-*` still relaxes it. Lynis's KRNL-5820 reads the same files in `find` order, which is directory order, and keeps the last `* hard core` line, so the name of a file does not settle its result; its reading of `* - core` lines is apart from that and decides when one is present (V, lynis 3.1.4 `tests_kernel`). `zethro-setup` therefore appends `*    -    core    0` to Debian's `limits.conf` (STANDARD CF-04) and keeps the drop-in. The doctor reads the limit by `prlimit` in a PAM session of `nobody`, under `runuser`, whose session runs `pam_limits` as a login's does (V, `/etc/pam.d/runuser`), `ulimit` needing a shell (ZT-03); a line of the limits files for one user or group is not seen by it. |
| HD-20 | On the desktop, closing the lid suspends the system on battery and on mains, the screen locks on the way to sleep, and the display blanks and locks after 10 minutes (decision of the project owner, H-49; E, the owner's laptop: lid close switched the display off only and opening it returned to the open session). The step `desktop` ships `xfce4-power-manager.xml` beside Debian's, in `/etc/xdg/zethro` and `/etc/skel`, with `logind-handle-lid-switch` true, so logind handles the lid, `lid-action-on-battery` and `lid-action-on-ac` 1 (suspend; V, `xfce4-power-manager` 4.20.0: 0 switches the display off, 1 suspends, 3 locks), `lock-screen-suspend-hibernate` true and `dpms-on-ac-sleep` and `dpms-on-battery-sleep` 10. Two paths that do not depend on each other make the lid work (H-50; E, the owner's laptop: the defaults applied and lid close did nothing): `/etc/systemd/logind.conf.d/zethro.conf` sets `HandleLidSwitch` and `HandleLidSwitchExternalPower` to `suspend` and `HandleLidSwitchDocked` to `ignore`, and `/etc/xdg/zethro/autostart/light-locker.desktop`, ahead of Debian's entry (LY-02), starts `light-locker` (PK-17) with `--lock-on-suspend --lock-after-screensaver=0 --no-late-locking`, so the session locks on every suspend whoever starts it. |
| HD-21 | On the desktop printing is off until its user turns it on, and needrestart scans no interpreter (decision of the project owner, H-52; the second security review before 1.0.2: CVE-2026-34990 lets a local user overwrite a file as root through cupsd in its default configuration, and Debian lists `cups` 2.4.10-3+deb13u2 vulnerable with no advisory planned; CVE-2024-48990 to 48992 reached root through needrestart's interpreter scan). The first boot's `zethro-setup` runs `systemctl disable --now` on `cups-browsed.service` when installed, `cups.path`, `cups.socket` and `cups.service`, never `mask`; once `/var/lib/zethro/setup.done` exists a later run, as `zethro-update` makes, leaves them as the user set them. `sudo systemctl enable --now cups` turns printing on (install guide, "Printing"). The doctor (R-SEC-12) reports "printing off" when `cups.service` is not active, "printing on, cupsd profile enforced" when every cupsd process is confined by `/usr/sbin/cupsd` in enforce mode by `aa-status --json`, and fails otherwise. Zethro's needrestart file sets `$nrconf{interpscan} = 0`. |

### 4.1 Lynis suggestions not taken

| Lynis test | Suggestion | Reason |
|---|---|---|
| - (R-SEC-02) | Profiles in complain mode | Debian's `apparmor` 4.1.0-1 ships 23 profiles in complain mode (V, `flags=(complain)` in 19 files of `/etc/apparmor.d/`; E, D05.1): `Xorg`, `plasmashell`, `plasmashell//QtWebEngineProcess`, `sbuild`, `sbuild-abort`, `sbuild-adduser`, `sbuild-apt`, `sbuild-checkpackages`, `sbuild-clean`, `sbuild-createchroot`, `sbuild-destroychroot`, `sbuild-distupgrade`, `sbuild-hold`, `sbuild-shell`, `sbuild-unhold`, `sbuild-update`, `sbuild-upgrade`, `transmission-cli`, `transmission-daemon`, `transmission-gtk`, `transmission-qt`, `unix-chkpwd`, `unprivileged_userns`. They stay as Debian ships them: no disable links, no enforce mode, which Debian has not tested. Decision of the project owner, D05.1. |
| USB-1000 | USB storage disabled | Both editions install and back up from USB sticks; the strict profile of R-SEC-10 limits USB devices with USBGuard instead (HD-04). Decision of the project owner, D05.1. |
| HRDN-7222 | Compilers for root only | Developer tools for every user are part of the product (R-TOOL-01 to R-TOOL-03). Decision of the project owner, D05.1. |
| ACCT-9628 | auditd | Part of the strict profile (HD-04), not of the default install. Decision of the project owner, D05.1. |
| FINT-4350 | A file integrity tool (AIDE) | Its database must be renewed after every update (decided when updates were unattended and daily; they are a person's from UP-01); `debsums` checks the package files. Decision of the project owner, D05.1. |
| HRDN-7230 | A malware scanner | A resident scanner and its signatures do not fit the memory limits of R-BASE-03. Decision of the project owner, D05.1. |
| DEB-0810 | `apt-listbugs` | Its apt hook stops an update that runs without a terminal (decided when updates were unattended; they are a person's from UP-01): without a terminal it answers no, so it aborts an installation when the bug tracker cannot be reached and holds back an upgrade that has a release-critical bug open (V, apt-listbugs 0.1.47 `logic.rb`). Decision of the project owner, D05.1. |
| PKGS-7394 | `apt-show-versions` | Its maintainer script builds a cache from apt's package lists and fails without them (V, apt-show-versions 0.22.15+nmu1 `postinst`; E, D05.1: "No information about packages!"), so an installation without network, the test image's among them, stops at stage 2 (03-installer ST-05); offline installations are the norm. Decision of the project owner, D05.1. |
| SSH-7408 | Port other than 22 | SSH listens on port 22 (06-network SS-01). |
| KRNL-6000 | Further sysctl keys of Lynis's profile | Not proposed in D05.1: `kernel.modules_disabled=1` stops every later module load, USB and Wi-Fi among them; `kernel.perf_event_paranoid` above 2 stops `perf` for developers (R-TOOL-02); the forwarding, ARP and ICMP keys keep the kernel's defaults, which are already off or harmless on a host that does not route. |
| AUTH-9230, AUTH-9286, AUTH-9328 | Hashing rounds, password ages and umask in `/etc/login.defs` | A Debian-owned file (STANDARD CF-04); the umask 027 comes from the PAM profile of HD-08, which Lynis does not read. |
| BANN-7126, BANN-7130 | Legal banner in `/etc/issue` and `/etc/issue.net` | Debian-owned files (CF-04). |
| PKGS-7370 | debsums from cron | `CRON_CHECK` is in `/etc/default/debsums`, a conffile of debsums (CF-04; V, debsums `conffiles`). |
| BOOT-5122 | A GRUB password | Not proposed in D05.1: the boot menu must stay usable without a password for recovery (02-base PK-05). |
| BOOT-5180, BOOT-5264 | Runlevels; hardened service units | No runlevels on systemd; the units are Debian's, and drop-ins for each service are not part of 1.0. |
| AUTH-9284 | Locked accounts | The locked accounts are Debian's system users. |
| FILE-6310 | `/home` and `/var` on their own partitions | The partition layout of 03-installer (one root file system on LVM) is outside D05.1. |
| FILE-7524 | Stricter file permissions | The files Lynis names in its profile, `/etc/crontab`, `/etc/ssh/sshd_config` and `/boot/grub/grub.cfg` among them, keep the modes their packages give them (CF-04). |
| LOGG-2154 | Logging to a remote host | A single machine has no log host; an administrator adds one. |
| LOGG-2190 | Deleted files still in use | A passing state of the running system, not a setting. |
| NAME-4028 | A DNS domain name | Addresses come from DHCP (06-network); no domain is configured. |
| TOOL-5002 | Automation tools | `zethro-setup` is the system's configuration tool; Lynis does not know it. |
| DEB-0880 | `jail.local` for fail2ban (server); fail2ban (desktop) | The server's jail settings are in `jail.d/zethro.conf` (HD-13), which updates leave alone as they would a `jail.local`. The desktop has no fail2ban (06-network SS-06). |
| PRNT-2307 | Stricter CUPS configuration (desktop) | CUPS's files keep the modes Debian gives them (CF-04). |

## 5. Secure coding checklist for own code

The checklist SC-01 to SC-13 of `docs/execution_plan.md` section 3 binds every script,
configuration generator and Zig tool. The classes that occur here:

| Where | Rule |
|---|---|
| `zethro-setup`, `zethro-update` | Every value from the environment, the edition file, a URL or an archive is validated by allow-list before use; commands are run with argument vectors, never through a shell string; files are written atomically and validated by their consumer before they take effect (ST-02); downloads are verified by checksum before unpacking (UP-01); no secret is logged (ST-06) |
| `zethro-doctor` | Reads system state and writes nothing outside the one private temporary directory under `/var/tmp` where it builds the examples (05 DV-01), created mode 0700 and removed before it exits, but for two things: its check of the netplan file runs `netplan generate`, which writes below `/run`, and its mode `--list-managed-ruleset`, which the firewall check runs in an empty network namespace, loads the managed ruleset where it is run. It changes to `/` before any command and runs Python isolated (S-01, security review before 1.0.2, finding 2). Its report escapes control characters from file contents it shows; `zethro why` prints the rule of a file's header as the file gives it |
| Preseed and shell glue | Fixed strings only; the one user-supplied value (the SSH key) is validated as an OpenSSH public key before it is written |
| Website generator | Static output; every text from the repository passes one HTML encoder; a Content-Security-Policy that forbids script on every page |
| Packaging | Maintainer scripts do only what `zethro-setup` steps do, through the same functions |

## 6. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version |
| 2 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). |
| 3 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). Listeners as D-07; ICMP limit global; Mounts by mount units only; no entropy check |
| 4 | 2026-10-18 | Firewall table and local chain; updates origin; login reboot notice (D02.2) |
| 5 | 2026-10-18 | Owner answers to D02.2: ruleset in `/etc/nftables.d/zethro.nft` loaded by a unit drop-in; FW-04 packet too big and DHCPv6 replies |
| 6 | 2026-10-18 | The desktop panel's reboot notice moves to D05.1 |
| 7 | 2026-10-23 | Sec. 5: the doctor's temporary directory for the examples (05 DV-01, D04.1) |
| 8 | 2026-10-23 | Sec. 4 files; accept_ra; services; HD-06 to HD-10 (D05.1) |
| 9 | 2026-10-23 | Owner answers to D05.1: `kernel.sysrq=0`, two kernel keys, FireWire, accounting, package tools; HD-11 `apparmor-profiles` not installed; HD-12, HD-13; sec. 4.1 |
| 10 | 2026-10-23 | Sec. 4.1: `apt-show-versions` not installed (E, D05.1) |
| 11 | 2026-10-23 | HD-12: the debconf answers given before the install (E, D05.1) |
| 12 | 2026-10-23 | Sec. 4.1: every remaining Lynis suggestion of D05.1 with its reason (HD-13) |
| 13 | 2026-10-23 | Owner decisions of D05.1: sec. 4.1 the 23 complain-mode profiles, `apt-listbugs` and `apt-show-versions` decided; HD-13 the fail2ban jail; the listing rule of revision 8 renumbered HD-14 |
| 14 | 2026-10-28 | HD-12: the sysstat answer also in the product preseed, for stage 1 (D07.1) |
| 15 | 2026-10-29 | Sec. 2: the chain `ssh`, the strict file's include; HD-04, the options of R-SEC-10; HD-15, the audit baseline; HD-16, the strict profile (D10 decisions, D10.1) |
| 16 | 2026-11-02 | HD-04: the options preseeded at install or chosen later; no install asks them (D10.10, decision of the project owner) |
| 17 | 2026-11-02 | Sec. 3: the panel's reboot notice removed (D10.12 item 10, decision of the project owner) |
| 18 | 2026-11-02 | HD-17 and sec. 4: the console quiet, `kernel.printk`, the drops in the journal alone (D10.12 item 4, decision of the project owner) |
| 19 | 2026-11-03 | Sec. 3: UP-01, zethro-update the only updater; sec. 4 Services; HD-18, Blueman's mechanism disabled at boot (D10.16, decisions of the project owner) |
| 20 | 2026-11-05 | Sec. 4 Core dumps, HD-19: the core limit in `limits.conf`, the doctor reading it from a login shell, R-SEC-11 (D10.21, decision of the project owner) |
| 21 | 2026-11-14 | Sec. 1, FW-03, sec. 4 Core dumps and Login, HD-09, HD-16, HD-19, sec. 4.1, sec. 5: each claim as the code has it (S-01, the security review before 1.0.2) |
| 22 | 2026-11-14 | HD-20: the lid, the lock on sleep and the blanking on the desktop (H-49, decision of the project owner) |
| 23 | 2026-11-15 | HD-20: logind handles the lid, light-locker locks on every suspend (H-50, decision of the project owner) |
| 24 | 2026-11-16 | Sec. 4 Services, HD-21: printing off on the desktop, needrestart's interpreter scan off, R-SEC-12 (H-52, decision of the project owner) |
