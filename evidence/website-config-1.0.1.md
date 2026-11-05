# Evidence: the website's configuration page against 1.0.1

Branch `dev/sweep-1.0`. Checked on 2026-11-01 (UTC) against the desktop image of 1.0.1
(SHA-256 `498a353dcf8a272f...`, as in the signing request) and the tag `v1.0.1` at
`91c73c6`. The Zethro packages were taken from the image's pool and unpacked. The managed
files are written by `zethro-setup` at the first boot, so each path was found in the
shipped binary (`grep -c -F -a`) and in the source at the tag. Marks: V found in the
shipped package or binary; S read in the source at the tag.

| # | The page says | Verdict | The correct value | Mark |
|---|---|---|---|---|
| 1 | SSH settings in `/etc/ssh/sshd_config.d/zethro.conf` | Wrong | `/etc/ssh/sshd_config.d/10-zethro.conf` (SS-01); its local file `/etc/zethro/local/10-zethro.conf` | V, S |
| 2 | The installer's network answers in `/etc/netplan/zethro.yaml` (wired) and `zethro-wifi.yaml` (Wi-Fi) | Right | The installer writes Debian's interfaces file; at the first boot `zethro-setup` moves it to `/etc/netplan/zethro.yaml`, a Wi-Fi interface to `/etc/netplan/zethro-wifi.yaml`, mode 0600 (NP-01, NP-06) | V, S |
| 3 | The nftables table is its own file, reloaded with `systemctl reload nftables` | Right | `/etc/nftables.d/zethro.nft`, table `inet zethro`; the drop-in `/etc/systemd/system/nftables.service.d/zethro.conf` sets both `ExecStart` and `ExecReload` to `nft -f` of it, and `/etc/nftables.conf` stays Debian's | V, S |
| 4 | New users get the Zethro shell from `/etc/skel` | Partly wrong | `/etc/skel/.zshrc` gives them the Zethro settings (it sources `/etc/zsh/zethro.zsh`); zsh itself, the login shell, comes from `DSHELL=/usr/bin/zsh` in `/etc/adduser.conf`, Debian's diverted. So `adduser` gives both; `useradd` without `-s` gives neither the shell nor, without `-m`, the skeleton | V, S |
| 5 | The specification ships under `/usr/share/doc/zethro` | Wrong | The specification does not ship: no file of `docs/` is in the image. `/usr/share/doc/zethro-<package>/` holds each package's `changelog` alone; the manual pages are in `/usr/share/man` | V |
| 6 | `zethro-update` writes `/etc/zethro/release` | Right | `/etc/zethro/release`, the installed `zethro-setup`'s version, mode 0644, written once `zethro-setup` has run after an update (ZU-05) | V, S |
| 7 | Local overrides go in `/etc/zethro/local/` | Right | `/etc/zethro/local/<name>`, the name each managed file's header gives (`edit /etc/zethro/local/<name> instead`); for nftables `/etc/zethro/local/nftables*.conf`, for netplan `zethro.yaml`, copied as `/etc/netplan/90-local-zethro.yaml` | V, S |

Not asked, seen on the way: the Zethro packages carry no `copyright` file under
`/usr/share/doc/<package>/`, which Debian policy asks for.
