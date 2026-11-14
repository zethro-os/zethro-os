# 06 Network

Specification chapter 6. Revision 13, 2026-11-14. Depends on: 01-overview, 02-base.

Netplan is the one place the network is configured (D-06). The classic commands are present
so nothing a person expects is missing.

## 1. Renderers

| Edition | Renderer | Why |
|---|---|---|
| Desktop | NetworkManager, with the applet in the panel | Wi-Fi, VPN and roaming need a desktop agent |
| Server | systemd-networkd | Fewer moving parts; fixed addresses |

Netplan on Debian 13 is `netplan.io` 1.1 (confirmed in D02.1).

## 2. Configuration

One file, `/etc/netplan/zethro.yaml`, written by `zethro-setup`, mode 0600, with a header
that names this chapter. Default content: every Ethernet interface by DHCP (IPv4 and IPv6),
Wi-Fi managed by NetworkManager on the desktop, nothing else.

| # | Rule |
|---|---|
| NP-01 | Debian's own `/etc/network/interfaces` is left empty except `lo`; a system that had interfaces there is migrated by `zethro-setup` into the netplan file, with the original kept as `interfaces.zethro-backup`, mode 0600, since it holds the passphrase of a Wi-Fi stanza (NP-06); a backup an earlier release left readable is set to 0600 (S-01, finding 4). The migration covers DHCP and static IPv4 (D02.1); from D06.1, static IPv6, bonds, bridges and VLANs (decision of the project owner, D02.1); and from D10.5 a Wi-Fi interface with WPA-PSK (NP-06; decision of the project owner, D10.5); anything else stops the step and leaves the file untouched (NP-05). The product preseed sets `netcfg/target_network_config` to `ifupdown`, so on both editions the installer writes the address of the install, DHCP or static, into that file and NP-01 carries it over (decision of the project owner, D06.2). Left to itself, netcfg 1.197 writes netplan when `netplan-generator` is installed at the end of stage 1, else a NetworkManager connection when `network-manager` is, as on the desktop, else the interfaces file; the desktop's address would then stay in NetworkManager's own file, beside the netplan file, and the migration would see only `lo` (V, `finish-install.d/55netcfg-copy-config` and the template of netcfg 1.197). |
| NP-02 | `netplan try` is the documented way to change a configuration; the guides never tell a user to edit NetworkManager or networkd files. |
| NP-03 | A file with a syntax error is rejected by `netplan generate` with the line number and the running configuration stays (R-NET-03); the doctor runs `netplan generate` as a check. From D06.2 the doctor reads every address the netplan file sets back: R-NET-01 names each, `static ADDRESS on NAME`, and R-NET-03 checks that each is on its interface (`ip -o address show dev NAME`), `ADDRESS in use on NAME`. |
| NP-04 | Hostname from the installer; `/etc/hosts` with the hostname on `127.0.1.1` as Debian does; mDNS off on the server; on the desktop avahi serves it on the local network (07, Services). |
| NP-05 | What NP-01 migrates (D06.1), each option to its netplan key: `inet static` and `inet6 static` with `address` (with a prefix length, or `netmask` as a dotted mask for IPv4 or a length for IPv6), `gateway` (a default route) and `dns-nameservers`, both families on one interface merged into one entry; `inet manual` only for an interface that is a member of a bond or bridge or the link of a VLAN, which then gets no address of its own; a bond, named by `bond-slaves` with its members (or `bond-master` on each member), with `bond-mode` (`mode`), `bond-miimon` (`mii-monitor-interval`), `bond-primary` (`primary`), `bond-lacp-rate` (`lacp-rate`) and `bond-xmit-hash-policy` (`transmit-hash-policy`); a bridge with `bridge_ports` or `bridge-ports` (`interfaces`, `none` for none), `bridge_stp` (`stp`) and `bridge_fd` (`forward-delay`); a VLAN named `<link>.<id>`, or any name with `vlan-raw-device`, its ID from the digits after the last dot or `vlan` (`id`, 1 to 4094, `link`). The method of a bond, bridge or VLAN is `dhcp`, `static` or `manual` as for any interface. Members are written under `ethernets` with DHCP off. Refused: hooks (`up`, `down`, `pre-up`, `post-down` and the like), `source-directory`, `mapping`, other methods and options, a member or link that is not configured in the file, an interface in two bonds or bridges. |
| NP-06 | A Wi-Fi stanza, as the installer writes it when it joins a network over Wi-Fi (E, machine H1 of the hardware checklist, D10.5): `iface <name> inet dhcp` or `inet static` with the options of NP-05, and `wpa-ssid <ssid>` and `wpa-psk <psk>`. The SSID is the rest of its line, 1 to 32 bytes, none a control byte; the PSK a passphrase of 8 to 63 printable ASCII characters, or 64 hexadecimal digits. Both go to `/etc/netplan/zethro-wifi.yaml`, mode 0600, its own managed file beside `zethro.yaml` (ST-03), under `wifis` with the addressing of NP-05 and one entry in `access-points`, the SSID as its key and the PSK as `password`, each in double quotes with `"` and `\` escaped. Netplan's networkd renderer, on the server, runs `wpa_supplicant` for the interface; NetworkManager does on the desktop. `wpa_supplicant` comes from `wpasupplicant`, which the installer installs from the netinst when it joins a Wi-Fi network (V, `pool/main/w/wpa/wpasupplicant_2.10-24_amd64.deb` of the 13.7.0 netinst); without `/usr/sbin/wpa_supplicant` the stanza is refused. Refused also: one of the two options without the other, `wpa-conf`, any other `wpa-` or `wireless-` option, a Wi-Fi interface in a bond, a bridge or as a VLAN's link. The PSK is in no log, no report line and no doctor line (03-installer ST-06). The doctor fails R-NET-01 while a `wpa-` line is left in `/etc/network/interfaces`, and, when `zethro-wifi.yaml` exists, while it is not mode 0600; otherwise it names the interface, `Wi-Fi NAME by netplan`. A cell has no Wi-Fi: unit tests run the migration on the installer's stanza. |

## 3. Name resolution and time

| Item | Setting |
|---|---|
| Resolver | systemd-resolved; `/etc/resolv.conf` is the stub link; `DNSOverTLS=opportunistic` and `DNSSEC=allow-downgrade` in `resolved.conf` (through the drop-in of 03-installer ST-09), both of which fall back to plain, unvalidated DNS when the resolver does not offer them, or when someone on the path removes them: they protect against a listener, not against an attacker who answers; the doctor compares the drop-in's text, not the resolver's state; LLMNR off, since resolved would otherwise listen on port 5355 of every address (07-security: nothing listens but SSH; E, D02.1) |
| Time | systemd-timesyncd against Debian's NTP pool, plain NTP without authentication; the hardware clock in UTC; the doctor checks that the service is active, not that the clock is synchronised |

## 4. Tools present on both editions

`ifconfig`, `route`, `netstat`, `arp` (`net-tools`); `ip`, `ss`, `bridge` (`iproute2`);
`ping`, `tracepath`; `traceroute`; `mtr`; `dig`, `nslookup`, `host`; `tcpdump`; `nmap`;
`nc`; `iperf3`; `ethtool`; `whois`; `curl`; `wget`; `rsync`; `ssh`, `scp`, `sftp`,
`ssh-keygen`. The doctor checks each by name (R-NET-02).

## 5. SSH

| Setting | Value | Rule |
|---|---|---|
| Server | Enabled on both editions; listens on port 22 on all addresses | SS-01 |
| Authentication | Public key only; `PasswordAuthentication no` once a key exists for the administrator; `PermitRootLogin no` | SS-02 |
| Algorithms | Debian 13 defaults minus the legacy set: only `curve25519-sha256`, `sntrup761x25519-sha512`, AES-GCM and ChaCha20 ciphers, `ed25519` and `ecdsa` host keys; RSA host key removed | SS-03 |
| Limits | `MaxAuthTries 3`, `LoginGraceTime 30`, `ClientAliveInterval 300`, `ClientAliveCountMax 2`, `TCPKeepAlive no` (the encrypted keep-alive above replaces it), `MaxSessions 2`; no forwarding: `X11Forwarding no`, `AllowAgentForwarding no`, `AllowTcpForwarding no`, `AllowStreamLocalForwarding no`; all by default, on both editions | SS-04 |
| Banner | None (no information for a scanner) | - |
| Logging | `LogLevel VERBOSE`, so key fingerprints are logged | SS-05 |
| fail2ban | Server edition: the sshd jail, 5 failures within 10 minutes, ban 1 hour | SS-06 |
| SS-07 | SSH is reached over the network only: `systemd-ssh-generator`, which offers SSH over `AF_VSOCK` and `AF_UNIX`, is masked by `/etc/systemd/system-generators/systemd-ssh-generator`, a link to `/dev/null` that `late.sh` writes in stage 1, before the first boot (03-installer IN-05). Only `late.sh` writes the link: a system made Zethro from stock Debian by `zethro-setup` (R-INST-04) has none, and the doctor does not check it. E, D07.1: with systemd 257.13 and the kernel 6.12.107 of the 13.7.0 netinst the generator prints `Failed to query local AF_VSOCK CID: Cannot assign requested address` and fails at every boot of a machine without a vsock transport. |

| # | Rule |
|---|---|
| SS-01 | The configuration is `/etc/ssh/sshd_config.d/10-zethro.conf`; Debian's file is not edited; `sshd -t` validates before the service reloads (03-installer ST-02). |
| SS-02 | The installer imports a key when given; without one, password login stays on and `zethro-doctor` reports it as a warning until a key is added, after which `zethro-setup` turns passwords off on the next run. |
| SS-03 | Post-quantum key exchange (`sntrup761x25519-sha512`) is preferred first in the list; the client configuration does the same. |
| SS-04 | Any of these may be relaxed in `/etc/zethro/local/10-zethro.conf`, which `10-zethro.conf` includes before its own settings; sshd keeps the first value it reads, so the local value wins. A file sorted after `10-zethro.conf` in `/etc/ssh/sshd_config.d/` relaxes nothing. The guide shows the X11 case. |
| SS-05 | Logs go to the journal; the doctor shows the last ten failed logins. Of this section the doctor (R-NET-04) reads from `sshd -T`: root login off, password login (a warning while on, whether or not a key exists), the first key exchange, every cipher, and no host key file named `rsa`; `Match` blocks, keyboard-interactive login, the rest of the key exchange list and the settings of SS-04 and of this rule are not read (S-01, the security review before 1.0.2). |
| SS-06 | fail2ban is not on the desktop edition, which is not expected to face the internet. On the server the limits come from `/etc/fail2ban/jail.d/zethro.conf` (07-security HD-13). |

## 6. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version |
| 2 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). |
| 3 | 2026-10-18 | LLMNR off (D02.1) |
| 4 | 2026-10-18 | NP-01: the limit of the migration (D02.1) |
| 5 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). Resolver setting names; SS-01 citation; SS-04 local file |
| 6 | 2026-10-23 | SS-04: no TCP or socket forwarding, two sessions, two missed keep-alives (D05.1 answers) |
| 7 | 2026-10-23 | SS-06: the file of the jail limits (D05.1 decisions) |
| 8 | 2026-10-23 | NP-01 and NP-05: static IPv6, bonds, bridges, VLANs migrated (D06.1) |
| 9 | 2026-10-23 | NP-01: the installer writes the interfaces file on both editions; NP-03: the doctor reads the static addresses back (D06.2) |
| 10 | 2026-10-28 | SS-07: `systemd-ssh-generator` masked (D07.1) |
| 11 | 2026-10-30 | NP-01, NP-06: a Wi-Fi interface with WPA-PSK migrated into its own netplan file (D10.5, decision of the project owner; E, machine H1) |
| 12 | 2026-11-14 | NP-01: the backup of the interfaces file mode 0600 (S-01, finding 4) |
| 13 | 2026-11-14 | Sec. 3, SS-05, SS-07: each claim as the code has it (S-01, the security review before 1.0.2) |
