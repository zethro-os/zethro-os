# Zethro OS Requirements Specification

Revision 35, 2026-11-16. Location: `docs/REQUIREMENTS.md`.

Zethro OS is a Debian-based system for desktops and servers. It is minimal, secure by
default, familiar to a mouse user, complete for a developer at first boot, with a
considered visual design.
The base is Debian stable, untouched; Zethro adds the desktop, the look, the tool set, the
network and security defaults, the installer and the pipeline that builds, tests and
publishes it. It is the home of the Zethro Core, a separate project that follows.

This document states what the system must be. How it is done is in `docs/spec/`; in what
order it is built is in `docs/execution_plan.md`.

## 0. Conventions

| Item | Rule |
|---|---|
| Identifiers | Permanent. A withdrawn item keeps its ID and gets state X. |
| Requirement | One sentence that can be checked. Each names the release by which it holds. |
| Traceability | Every requirement names its source. Commits and increments cite requirement IDs. |
| Text | Plain ASCII. |
| Increment | `Dnn.m` names an increment of `docs/execution_plan.md` |

| Column | Values |
|---|---|
| Pri | M must, S should, C could |
| Rel | Release by which the requirement holds: 0.1 to 0.9, 1.0, 2.0 |
| Chk | T boot test in the emulator, U unit test, H run on hardware, I inspection, A audit tool (Lynis, OpenSCAP): the report has no finding outside the accepted list of 09-testing |
| St | O open, P in progress, D done, V verified, X withdrawn |

## 1. Sources

| ID | Statement |
|---|---|
| S-01 | A Debian-based distribution: minimal, stable, no bells and whistles, one tool fit for purpose. |
| S-02 | A desktop a mouse user finds familiar; not a tiling window manager. Lightweight and comfortable. |
| S-03 | Visual design: a dark theme in violet with translucency and low-contrast nuances, serious and restful to the eyes, not pure black; an original Zethro wallpaper; the appearance of a workstation vendor of 2030. The installer carries the same identity. Resource efficient. |
| S-04 | Two-stage installation: a decent graphical installer, then a script that finishes and beautifies the system. The Ubuntu Server minimal installer is the reference for the feel. |
| S-05 | Out of the box: SSH, the network suite with netplan, `ifconfig` and the classic commands present, no missing tools after a fresh install. |
| S-06 | Developer set at first boot: GCC, the latest stable Python, Zig, nano, a good editor (Lite XL), Midnight Commander, ping and the network tools. |
| S-07 | A modern shell with colour, completion and a structured prompt by default. |
| S-08 | Security focus, inspired by the FreeBSD policy and by security-oriented distributions. |
| S-09 | Built and updated automatically; always current; a website publishes it. |
| S-10 | It is the underlayer for the Zethro Core. |
| S-11 | Own code is compact, commented, minimal, OWASP-compliant; tests before code; documents before code; one increment at a time. |

## 2. Decisions

| ID | Decision | Reason | Src |
|---|---|---|---|
| D-01 | Base: Debian 13 stable, 64-bit, pinned to its point releases. No package of Debian is replaced or patched; Zethro adds packages, configuration and its own tools. | Five years of security support for free; nothing to maintain that Debian maintains (S-01, S-09). | S-01 |
| D-02 | Desktop: Xfce 4.20 with a Zethro theme. MATE is the recorded alternative. | Familiar window-and-menu model, lightest full desktop in Debian, GTK, stable for a decade (S-02, S-03). | S-02 |
| D-03 | Look: one Zethro theme set, dark by default with a light variant: deep violet grey backgrounds, never black; violet as the identity colour; translucent panels; GTK theme and icon set built from Debian-packaged themes with Zethro colours; Inter and JetBrains Mono; custom wallpaper; one mark and wordmark carried from the boot menu through the installer, first boot, login and desktop to the website. | S-03. Packaged themes keep maintenance low; the palette, the mark and the installer skin make it recognisable and continuous. | S-03 |
| D-04 | Shell: zsh with Starship prompt, zsh-autosuggestions, zsh-syntax-highlighting, fzf, a Zethro configuration. bash stays installed as `/bin/sh` companion and for scripts. | S-07: colour, completion and suggestions by default without leaving POSIX habits. | S-07 |
| D-05 | Installation in two stages: stage 1 is the Debian installer (graphical mode) driven by a Zethro preseed, producing a minimal system; stage 2 is `zethro-setup`, run on first boot, which installs the Zethro set, applies the theme and the security baseline and verifies itself. A live image with a graphical installer is release 2.0. | S-04. The Debian installer is reliable and supported; the preseed gives the "few questions" feel; stage 2 is where Zethro lives and can be re-run on any Debian 13. | S-04 |
| D-06 | Network: NetworkManager for the desktop with netplan as the configuration front end (netplan renders to NetworkManager); `net-tools`, `iproute2`, `bind9-dnsutils`, `traceroute`, `mtr`, `tcpdump`, `nmap`, `netcat`, `iperf3`, `ethtool`, `whois`, `curl`, `wget`, `openssh-client` and `openssh-server` installed. | S-05. Netplan is the one configuration file; the classic commands exist so nothing is missing. | S-05 |
| D-07 | Security baseline on by default: nftables firewall closed inbound except SSH; SSH keys only, no root login; AppArmor enforced; unattended security updates; sudo with a timeout and logging; hardened kernel settings; no service listening on a non-loopback address besides SSH; `systemd-resolved` on 127.0.0.53 and `systemd-timesyncd` (client only) are the stated exceptions, and client sockets are not listeners; Secure Boot works through Debian's signed shim; full-disk encryption offered by the installer. Lynis score and a CIS-style checklist are the measures. | S-08. FreeBSD's principle: ship closed, open deliberately, log what matters. | S-08 |
| D-08 | Own code: Zig 0.17.0 for the Zethro tools (`zethro-setup`, `zethro-doctor`, `zethro-update`, the image builder, the QEMU matrix runner of 09-testing, lint, theme generator), built for x86-64-v3 and linked dynamically against Debian's own C libraries for TLS and HTTP (`libcurl4`, `libssl3`), seccomp (`libseccomp2`) and nftables (`libnftables1`); no other C library without a decision here; those libraries are named per chapter, never vendored, never patched. POSIX shell only for the thin glue the Debian installer and first boot require; Python only for website generation. No other language, no C source of our own. | One toolchain, no runtime, C ABI without a foreign-function layer; Debian carries and patches the C underneath, as it carries the packages (D-01). The reason is consistency and safety, not speed: these tools have no hot path. | S-11 |
| D-09 | Pipeline: images are built from a locked package list by `zig build` on a build machine, reproducibly (same inputs, same bytes), boot-tested in QEMU in a matrix, signed, and published with checksums; an apt repository `zethro` holds the Zethro packages; releases follow Debian point releases within one week. | S-09. | S-09 |
| D-10 | Editions: `desktop` (Xfce, full set) and `server` (no desktop, same tools and baseline). One build, two package lists. | Servers and the Core need the same base without a desktop. | S-10 |
| D-11 | Releases: 0.1 to 0.9 build the system; 1.0 is the first public release with the website; 2.0 adds the live installer, the Core preinstalled and tuned kernel editions. | Reuses the Zethro release discipline. | S-11 |
| D-12 | Repository of record on GitHub (organisation `zethro-os`, Team plan, private until 1.0, protected `main`); two identical build hosts, A away from home and B at home (described in `docs/PROCESS.md`), continue the same work from the last push; a backup host at home receives nightly bundles. | Two locations, one origin, never one copy. | S-09 |
| D-13 | Name: Zethro OS. Editions are named by purpose, never by a hardware vendor. | Trademark hygiene. | - |

## 3. Releases

| Release | Deliverable | Exit criterion |
|---|---|---|
| 0.1 | Image pipeline | `zig build image` produces a bootable Debian 13 netinst-based installer image with the Zethro preseed; it installs unattended in QEMU to a minimal system that boots to a login. |
| 0.2 | Stage 2 setup | `zethro-setup` turns the minimal system into Zethro OS server edition: tools, shell, network, baseline; `zethro-doctor` reports all checks green. |
| 0.3 | Desktop and look | Desktop edition: Xfce, theme, fonts, icons, wallpaper, boot and login screens; screenshots match the design; idle memory under 700 MiB. |
| 0.4 | Developer set | GCC, Python, Zig, git, editors, Midnight Commander and the network suite installed and verified by `zethro-doctor`; a sample C, Python and Zig program build and run. |
| 0.5 | Security baseline | Lynis hardening index at least 80; every item of the checklist in 07-security passes; firewall, SSH, AppArmor and updates verified in the emulator. |
| 0.6 | Installer polish | The preseed asks only language, keyboard, disk, encryption, user, an optional SSH key; encryption and UEFI boot verified; installation time within R-INST-07. |
| 0.7 | Update channel and apt repository | Zethro packages come from the signed `zethro` repository; `zethro-update` moves a system to the current release; a 0.6 system updates to 0.7 in the test. |
| 0.8 | Test matrix and hardware | QEMU matrix (UEFI, BIOS, 2 and 8 GiB at 4 CPUs, with and without encryption, both editions) nightly; installed and verified on three physical machines. |
| 0.9 | Website and documents | Website generated by the pipeline with downloads, checksums, signatures, install guide, screenshots; documents complete. |
| 1.0 | Public release | Signed images, repository live, website live, GitHub mirror; every requirement of 1.0 verified. |
| 2.0 | Live installer, Core, kernel editions | Live image with a graphical installer; the Zethro Core preinstalled; tuned kernel editions as an option. |

## 4. Requirements

### 4.1 BASE: base system

| ID | Requirement | Pri | Rel | Src | Chk | St |
|---|---|---|---|---|---|---|
| R-BASE-01 | The system is Debian 13 stable, amd64; every package but Zethro's own comes unmodified from Debian's repositories. | M | 0.1 | S-01 | I | D |
| R-BASE-02 | The installed package set is a locked list per edition kept in the repository; nothing outside the list is installed by the images. | M | 0.1 | S-01 | U, T | P |
| R-BASE-03 | The server edition installs in under 2560 MiB of disk and idles under 384 MiB of memory; the desktop edition under 6 GiB and 800 MiB. Memory is `MemTotal` less `MemAvailable`, the figure `free` reports as used, idle on the smallest matrix cell of the edition 60 seconds after boot, measured by `zethro-doctor` with its own process excluded. Disk is what the installed file systems use, less the pool of a test image (`/var/lib/zethro/pool`, 03-installer IN-07), a test artefact the product image does not carry. Note: the server's limit was 2 GiB until D04.1; Zig 0.17.0 alone is 406 MiB unpacked (E, D04.1) and R-TOOL-03 puts it on both editions. Note: the earlier limits, 300 and 700 MiB, assumed process memory only; the kernel's unreclaimable share on a 2 GiB guest is about 150 MiB (E, D03.1). | M | 0.3 | S-01, S-03 | T | D The 800 MiB of the desktop is the figure of the smallest matrix cell, a virtual machine; on hardware, on a machine larger than that cell, the desktop idles under 1300 MiB, as measured 1267 MiB on the test host with Xorg on a discrete card, and `zethro-doctor` judges that figure (decision of the project owner, D10.12). |
| R-BASE-04 | Boot to login in under 20 seconds on the reference box, with no service that waits for the network. | S | 0.3 | S-03 | H | P |
| R-BASE-05 | The system runs under QEMU, VirtualBox, on UEFI and BIOS machines, with Secure Boot on. | M | 0.8 | S-01 | T, H | P |
| R-BASE-06 | `zethro-doctor` verifies every requirement marked T or H of releases up to 1.0 that a running system can check, and prints one line per check. | M | 0.2 | S-11 | T | P |

### 4.2 INST: installation

| ID | Requirement | Pri | Rel | Src | Chk | St |
|---|---|---|---|---|---|---|
| R-INST-01 | Stage 1: the Debian installer in graphical mode with a Zethro preseed asks only six questions: language, keyboard, user name and password, whether to encrypt, disk, and an optional SSH public key; everything else is preset. | M | 0.6 | S-04 | T | D |
| R-INST-02 | Stage 1 produces a minimal system that boots to a login with networking and SSH; stage 2 starts on first boot and needs no further input. | M | 0.2 | S-04 | T | D |
| R-INST-03 | Stage 2 (`zethro-setup`) is idempotent: running it again on a finished system changes nothing and reports so. | M | 0.2 | S-04 | T | D |
| R-INST-04 | Stage 2 runs on any Debian 13 system, not only on one installed by stage 1, and turns it into Zethro OS. | M | 0.2 | S-04 | T | P |
| R-INST-05 | Full-disk encryption (LUKS2) is offered and verified. | M | 0.6 | S-08 | T | D |
| R-INST-06 | A live image with a graphical installer (Calamares) and the Zethro desktop. | M | 2.0 | S-04 | T | O |
| R-INST-07 | Stage 1 completes within 15 minutes and stage 2 within 10 on the reference box. | S | 0.6 | S-04 | H | O |

### 4.3 DESK: desktop and look

| ID | Requirement | Pri | Rel | Src | Chk | St |
|---|---|---|---|---|---|---|
| R-DESK-01 | Xfce 4.20 with a panel, application menu, window buttons and tray laid out as 04-desktop specifies; a mouse user needs no documentation. | M | 0.3 | S-02 | I | P |
| R-DESK-02 | The Zethro theme: GTK theme, icon theme, cursor, fonts, wallpaper, Plymouth, GRUB and login screen, dark by default, light variant selectable. | M | 0.3 | S-03 | I |P |
| R-DESK-03 | One application per job, preinstalled: terminal, file manager, text editor, browser, image viewer, document viewer, archive tool, settings. | M | 0.3 | S-01 | I | P |
| R-DESK-04 | Screen scaling, keyboard layouts, Wi-Fi, Bluetooth, sound and printing work from the settings application without the terminal. | M | 0.3 | S-02 | H | O |
| R-DESK-05 | The look is documented as a design sheet (colours, type, spacing, states) and the theme is generated from it. | S | 0.3 | S-03 | I |P |
| R-DESK-06 | The Zethro mark, wordmark and palette appear at every step from the installer boot menu through the installer screens, first boot and login to the desktop, generated from the same design sheet. | M | 0.6 | S-03 | I, T | D |

### 4.4 TOOL: shell and developer set

| ID | Requirement | Pri | Rel | Src | Chk | St |
|---|---|---|---|---|---|---|
| R-TOOL-01 | Default shell for users: zsh with the Zethro configuration: Starship prompt, syntax highlighting, autosuggestions, history search, fzf, sensible aliases; bash remains for scripts. | M | 0.2 | S-07 | T | D |
| R-TOOL-02 | Installed: GCC 14, make, pkg-config, gdb, git, Python 3.13 with pip and venv, Zig 0.17.0, nano, micro, Lite XL (desktop), Midnight Commander, htop, tmux, tree, jq, ripgrep, fd, bat, unzip, rsync. | M | 0.4 | S-06 | T | P |
| R-TOOL-03 | Zig is installed from the official release archive, verified by checksum, under `/opt/zig`, with `zig` on the path; the version is pinned in the package list. | M | 0.4 | S-06 | T | P |
| R-TOOL-04 | A sample C program, Python script and Zig program in `/usr/share/zethro/examples` build and run on a fresh install. | M | 0.4 | S-06 | T | P |
| R-TOOL-05 | Manual pages and `--help` work for every installed command-line tool; `man` is installed. | M | 0.4 | S-05 | T | P |

### 4.5 NET: network

| ID | Requirement | Pri | Rel | Src | Chk | St |
|---|---|---|---|---|---|---|
| R-NET-01 | Netplan is the configuration front end; the desktop renders to NetworkManager, the server to systemd-networkd; one documented file at `/etc/netplan/zethro.yaml`. | M | 0.2 | S-05 | T | P |
| R-NET-02 | `ifconfig`, `route`, `netstat`, `ip`, `ss`, `ping`, `traceroute`, `mtr`, `dig`, `nslookup`, `host`, `tcpdump`, `nmap`, `nc`, `iperf3`, `ethtool`, `whois`, `curl`, `wget`, `rsync`, `ssh`, `scp`, `sftp` are present on both editions. | M | 0.2 | S-05 | T | D |
| R-NET-03 | `netplan apply` and `netplan try` work on a fresh install; a wrong file is rejected with the line number and the old configuration stays. | M | 0.2 | S-05 | T | P |
| R-NET-04 | SSH server enabled, keys only, root login off, modern ciphers only; the installer imports the user's public key when given. | M | 0.2 | S-05, S-08 | T | P |
| R-NET-05 | Time synchronised by systemd-timesyncd; DNS through systemd-resolved with DNS over TLS when the resolver supports it. | S | 0.2 | S-08 | T | D |

### 4.6 SEC: security

| ID | Requirement | Pri | Rel | Src | Chk | St |
|---|---|---|---|---|---|---|
| R-SEC-01 | nftables firewall: inbound closed except SSH; outbound open; logging of dropped connections rate-limited. | M | 0.2 | S-08 | T | P |
| R-SEC-02 | AppArmor enforced with Debian's profiles; no profile in complain mode that Debian ships in enforce mode, on a fresh install. Note: Debian's `apparmor` 4.1.0-1 ships 23 profiles in complain mode (E, D05.1); they stay as Debian ships them (07-security sec. 4.1). | M | 0.5 | S-08 | T | D |
| R-SEC-03 | Security updates install automatically daily; kernel updates are applied with a reboot notice, never a forced reboot. | M | 0.2 | S-08 | T | P |
| R-SEC-04 | Kernel and system hardening settings of 07-security (sysctl, module blacklist, core dumps, ptrace scope, mount options) applied and verified. | M | 0.5 | S-08 | A, T | D |
| R-SEC-05 | No service listening on a non-loopback address on a fresh install except SSH (`systemd-resolved` on 127.0.0.53 and `systemd-timesyncd`, client only, are the exceptions of D-07); `zethro-doctor` lists listening sockets and fails on an unknown one. | M | 0.2 | S-08 | T | D |
| R-SEC-06 | Lynis hardening index at least 80 on both editions; every finding below that is either fixed or listed with its reason in 07-security. | M | 0.5 | S-08 | A | D |
| R-SEC-07 | Secure Boot works with Debian's signed shim and kernel; `zethro-doctor` reports its state. | M | 0.8 | S-08 | H | P |
| R-SEC-08 | Images, packages and the repository index are signed; `zethro-update` and apt verify before install. | M | 0.7 | S-08 | T ||| D |
| R-SEC-09 | Own code follows the secure coding checklist SC-01 to SC-13 of `docs/execution_plan.md`; every script validates its inputs and never builds a command from unvalidated text. | M | 0.1 | S-11 | I | D |
| R-SEC-10 | Optional at install: USBGuard, auditd with a baseline rule set, and a stricter profile (no SSH, no outbound except updates) for the server edition. | S | 1.0 | S-08 | T | D |
| R-SEC-11 | The hard core limit of a login shell is zero on a fresh install; `zethro-doctor` reads it from a login's PAM session. | M | 1.0.2 | S-08 | T | D |
| R-SEC-12 | Printing is off on a fresh desktop until the user turns it on; `zethro-doctor` fails when cupsd runs outside its AppArmor profile in enforce mode. | M | 1.0.2 | S-08 | T | D |

### 4.7 PIPE: pipeline and updates

| ID | Requirement | Pri | Rel | Src | Chk | St |
|---|---|---|---|---|---|---|
| R-PIPE-01 | `zig build image` builds the installer image for both editions from the locked package list and the preseed, with nothing but Zig, the Debian tools it drives and network access to the Debian mirror. | M | 0.1 | S-09 | T | D |
| R-PIPE-02 | Two builds from the same commit and the same Debian snapshot produce identical images. | M | 0.7 | S-09 | T || D |
| R-PIPE-03 | Every image boots in QEMU and installs unattended before it is published; the matrix of 09-testing runs nightly, and the full matrix completes within 3 hours on the build machine. | M | 0.1 | S-09, S-11 | T | P |
| R-PIPE-04 | Zethro packages (`zethro-setup`, `zethro-doctor`, `zethro-update`, `zethro-theme`, `zethro-examples`) are Debian packages in the signed `zethro` apt repository. | M | 0.7 | S-09 | T || D |
| R-PIPE-05 | `zethro-update` upgrades a system to the current release, reports what changed, and can be undone for the Zethro part. | M | 0.7 | S-09 | T || D |
| R-PIPE-06 | A Debian point release is followed by a Zethro release within one week, built and tested by the pipeline without manual steps. | M | 1.0 | S-09 | I | D |
| R-PIPE-07 | The website is generated by the pipeline from the repository: downloads, checksums, signatures, screenshots, install guide, changelog. It is static and carries no script. | M | 0.9 | S-09 | I | D |
| R-PIPE-08 | An image builds within 30 minutes on the build machine. | S | 0.4 | S-09 | T | O |

### 4.8 DOC: documentation and process

| ID | Requirement | Pri | Rel | Src | Chk | St |
|---|---|---|---|---|---|---|
| R-DOC-01 | Every own code and configuration file starts with the SPDX line, then the copyright line `Copyright 2026 George Vasilache <george@zethro.pro>` (decision of the project owner, D10.8), and a header: purpose, specification section; Markdown, HTML, SVG and `.theme` files carry the licence through `LICENSE`. | M | 0.1 | S-11 | I | D |
| R-DOC-02 | Documents before code: a configuration or a package enters the system only after its chapter says so. | M | 0.1 | S-11 | I | D |
| R-DOC-03 | Install guide, user guide (desktop and shell basics), administrator guide (netplan, firewall, updates). | M | 0.9 | S-09 | I | D |
| R-DOC-04 | One increment at a time, tests first, review before merge, as `docs/execution_plan.md` section 2. | M | 0.1 | S-11 | I | D |

### 4.9 RT: Core readiness

| ID | Requirement | Pri | Rel | Src | Chk | St |
|---|---|---|---|---|---|---|
| R-RT-01 | The server edition provides what the Zethro Core needs: cgroups v2, Landlock, seccomp, user namespaces, nftables, eBPF tools, AppArmor, all verified by `zethro-doctor`. Note: sched_ext moved to R-RT-02; Debian 13's kernel is built without it (V, `CONFIG_SCHED_CLASS_EXT` not set in the configuration of 6.12.107+deb13-amd64, D10.1). | M | 1.0 | S-10 | T | D |
| R-RT-02 | Tuned kernel editions (x86-64-v3 and v4 builds of the Debian kernel source with a minimal configuration and sched_ext) as an optional package. | S | 2.0 | S-10 | T, H | O |
| R-RT-03 | The Zethro Core is preinstalled on both editions. | M | 2.0 | S-10 | T | O |

## 5. Limits of release 1.0

| ID | Limit |
|---|---|
| L-01 | amd64 only. |
| L-02 | No live image; installation is from the installer image only. |
| L-03 | Zig and Lite XL are not Debian packages: they are installed from upstream release archives under `/opt`, verified by checksum, updated by `zethro-update`. |
| L-04 | Starship is installed from its upstream release archive the same way until Debian packages it. |
| L-05 | The look is built from packaged themes with Zethro colours; a theme written from scratch is later. |
| L-06 | Switching to light changes the GTK theme only; the icons and the window decorations stay as in the dark variant (04-desktop TH-04). |

## 6. Risks

| ID | Risk | Response |
|---|---|---|
| K-01 | A distribution is a maintenance commitment measured in years. | Debian carries the packages; the pipeline carries the releases; the Zethro part stays small enough for one person. |
| K-02 | The first-boot stage fails on hardware the emulator does not show. | `zethro-setup` is idempotent and resumable; three physical machines in the matrix; `zethro-doctor` tells what is missing. |
| K-03 | Netplan on Debian is less travelled than on Ubuntu. | Tested in the matrix on both renderers; the classic tools stay present; the netplan file is the only configuration the guides mention. |
| K-04 | Hardening breaks something a user expects. | Every setting has a test and a documented way to relax it; Lynis is a measure, not a goal in itself. |
| K-05 | Upstream archives (Zig, Lite XL, Starship) change URLs or checksums. | Pinned versions with checksums in the package list; a failed check fails the build, never installs. |
| K-06 | Scope creep toward a general distribution. | The package list is the contract; an addition needs a requirement and a chapter. |

## 7. Repository

| Path | Content |
|---|---|
| `build.zig` | The pipeline: `image`, `test`, `check`, `repo`, `site` |
| `conf/` | Package lists per edition; preseed; netplan, nftables, sysctl, SSH, AppArmor, unattended-upgrades configurations |
| `theme/` | Design sheet, colours, wallpaper sources, GTK and icon theme overrides, Plymouth, GRUB, login theme |
| `tools/` | Zig sources: `zethro-setup` (`setup.zig`, `setup/`), `zethro-doctor`, `zethro-update`, the image builder (`image.zig`, `image_build.zig` and their helpers), the matrix runner (`matrix.zig`), the lint (`lint.zig`), and from D03.2 the theme generator (`theme.zig`) |
| `pkg/` | Debian packaging of the Zethro packages |
| `tests/` | QEMU matrix definitions, expectation files, hardware checklist |
| `site/` | Website generator and content |
| `docs/` | This specification, the plan, the standard, the specification chapters, the guides |
| `docs/PROCESS.md` | Working rules, machines, identities |
| `evidence/` | One file per increment: the commands run, their results, the delivery note |

## 8. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version: Zethro OS as a Debian-based system; the kernel project becomes heritage. |
| 2 | 2026-10-18 | States after D01.1: R-BASE-01, R-SEC-09, R-DOC-04 done; R-BASE-02, R-DOC-01 in progress. No requirement text changed. |
| 3 | 2026-10-18 | By the project owner: D-06 names `bind9-dnsutils` (`dnsutils` is not a package in Debian 13, 02-base V); R-DOC-01 binds code and configuration, other files carry the licence through `LICENSE`; R-DOC-01 done. |
| 4 | 2026-10-18 | States after D01.2: R-PIPE-01 done; R-PIPE-03 in progress (nightly matrix in D08.1). No requirement text changed. |
| 5 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). D-08, D-12, release 0.6; R-INST-07 and R-PIPE-08 added. |
| 6 | 2026-10-18 | States after D02.1: R-INST-02, R-INST-03, R-NET-05 done; R-INST-04, R-NET-01, R-NET-03, R-NET-04 in progress. No requirement text changed. |
| 7 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). D-12 build hosts. R-PIPE-03, D-08, D-07 and R-SEC-05, R-INST-07 source, R-NET-02, conventions, Chk A, repository layout. |
| 8 | 2026-10-18 | Repository hygiene. Repository layout: the process in `docs/`; citations follow |
| 9 | 2026-10-18 | States after D02.2: R-TOOL-01, R-NET-02, R-SEC-05 done; R-BASE-06, R-SEC-01, R-SEC-03 in progress. No requirement text changed. |
| 10 | 2026-10-18 | Owner answers to D02.2: D-07, client sockets are not listeners. |
| 11 | 2026-10-18 | By decision of the project owner (D03.1): R-BASE-03 limits 384 and 800 MiB, the measure and its note. |
| 12 | 2026-10-18 | States after D03.1: R-BASE-03 done; R-DESK-01, R-DESK-03 in progress (inspection of the screenshots). No requirement text changed. |
| 13 | 2026-10-18 | By decision of the project owner (D03.1 answers): R-BASE-03 measured on the smallest matrix cell of the edition. |
| 14 | 2026-10-19 | States after D03.2: R-DESK-02, R-DESK-05 in progress. No requirement text changed. |
| 15 | 2026-10-23 | By decision of the project owner (D03.2 answers): L-06, the scope of the light switch. |
| 16 | 2026-10-23 | States after D04.1: R-TOOL-02, R-TOOL-03, R-TOOL-04, R-TOOL-05 in progress. No requirement text changed. |
| 17 | 2026-10-23 | By decision of the project owner (D04.1 answers): R-TOOL-05 binds every installed command-line tool. Lite XL, a graphical editor, has no manual page and no option but its files to open (05-shell-tools DV-03, V), so it is outside the rule. |
| 18 | 2026-10-23 | By decision of the project owner (D04.1 cells): R-BASE-03 server disk 2560 MiB, measured without the test image's pool; desktop unchanged. |
| 19 | 2026-10-23 | By decision of the project owner (D05.1 decisions): R-SEC-02, no profile in complain mode that Debian ships in enforce mode. |
| 20 | 2026-10-23 | States after D05.1: R-SEC-02, R-SEC-04, R-SEC-06 done. No requirement text changed. |
| 21 | 2026-10-23 | By decision of the project owner (D06.1 decisions): R-INST-01 names six questions, the sixth an optional SSH public key, in the installer's order; R-INST-07 without the mirror clause, since stage 1 installs from the image alone (03-installer IN-05); release 0.6 names the key. |
| 22 | 2026-10-23 | States after D06.1: R-INST-01, R-INST-05 done; R-DESK-06 in progress, its screenshot cells in D08.1 (decision of the project owner). No requirement text changed. |
| 23 | 2026-10-29 | States after D07.1: R-PIPE-02, R-PIPE-04 done; R-SEC-08 in progress, `zethro-update` with D07.2 |
| 24 | 2026-10-29 | States after D07.2: R-PIPE-05, R-SEC-08 done |
| 25 | 2026-10-29 | By decision of the project owner (D08.1 decisions): release 0.8, the matrix at 2 and 8 GiB with 4 CPUs a cell, in place of 2 and 8 CPUs. No requirement changes state |
| 26 | 2026-10-29 | States after D08.2: R-DESK-06 done; R-BASE-04, R-BASE-05, R-SEC-07 in progress, their hardware items in `tests/hardware.md` the project owner's. No requirement text changed |
| 27 | 2026-10-29 | States after D09.1: R-PIPE-07, R-DOC-03 done. No requirement text changed |
| 28 | 2026-10-29 | By decision of the project owner (D10 decisions): sched_ext moves from R-RT-01 to R-RT-02, the tuned kernels of 2.0, since Debian 13's kernel lacks it. No requirement changes state |
| 29 | 2026-10-30 | States after D10.1: R-RT-01, R-SEC-10 done. No requirement text changed |
| 30 | 2026-10-30 | States after D10.2: R-PIPE-06 done by its rehearsal. No requirement text changed |
| 31 | 2026-10-31 | By decision of the project owner (D10.8): R-DOC-01 names the copyright line after the SPDX line. No requirement changes state |
| 32 | 2026-11-01 | By decision of the project owner (D10.9): D-12 names the build hosts by role. No requirement changes state |
| 33 | 2026-11-02 | By decision of the project owner (D10.12 item 7): R-BASE-03 the desktop's idle memory on hardware, 1300 MiB, measured 1267 MiB. No requirement changes state |
| 34 | 2026-11-05 | By decision of the project owner (D10.21): R-SEC-11, the hard core limit of a login shell. No other requirement changes state |
| 35 | 2026-11-16 | By decision of the project owner (H-52): R-SEC-12, printing off on the desktop. No other requirement changes state |
