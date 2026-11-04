# 04 Desktop and look

Specification chapter 4. Revision 17, 2026-11-02. Depends on: 01-overview, 02-base, 09-testing.

Xfce 4.20 (D-02), themed as Zethro (D-03). The goal: a mouse user is at home in one minute,
and the screen looks like it was designed this decade.

## 1. Layout

| Element | Setting |
|---|---|
| Panel | Two: a top bar, 28 px, with the workspace name at the left, a motto in the centre (`Make the day count!` by default, one line in `design.zon`) and wireless, wired, sound and battery at the right; a bottom panel, 40 px, dark, slightly translucent: application menu (Whisker) at the left with the Zethro mark; window buttons, icons only, grouped; at the right: tray and clock (24 h, `Mon 15 Oct 21:40`) |
| Desktop | Wallpaper only; no icons by default; right click gives the application menu |
| Windows | Title bar with three round buttons at the right: minimise and maximise in the border colour, close in the error colour `#E27C86`; 10 px rounded corners; thin 1 px border in the accent colour on the focused window; 12 px shadow |
| Workspaces | Two; switch with Ctrl+Alt+arrows; shown in the panel only when more than one is in use |
| Keyboard | Super opens the menu; Super+T terminal; Super+E files; Super+L lock; Print screenshot; Alt+Tab with previews |
| Login | LightDM with the GTK greeter in the Zethro theme: wallpaper, centred user card, session selector hidden unless several sessions exist |
| Boot | Plymouth and GRUB per section 2.1, 3 s menu timeout |
| Display | Fractional scaling available in the settings; the greeter follows the chosen scale |

### 1.1 Where the layout lives

| # | Rule |
|---|---|
| LY-01 | The Xfce defaults are files under `/etc/xdg/zethro/xfce4/`, written by `zethro-setup` step `desktop`: `panel/default.xml` (the two panels), and in `xfconf/xfce-perchannel-xml/`: `xfwm4.xml` (two workspaces, the buttons at the right, Alt+Tab with previews, compositing and vsync on), `xfce4-keyboard-shortcuts.xml` (Super, Super+T, Super+L, which locks with `light-locker` through LightDM) and `xfce4-desktop.xml` (no icons). Debian's files under `/etc/xdg/xfce4/` stay as shipped (STANDARD CF-04). |
| LY-02 | `/etc/X11/Xsession.d/56zethro-xdg`, a sourced fragment of Debian's session script (STANDARD LG-02 exception), puts `/etc/xdg/zethro` before the other directories of `XDG_CONFIG_DIRS` for the session and its D-Bus services, as Debian's `55xfce4-session` does for `XDG_DATA_DIRS`. xfconf merges the system files of a channel in the order of `XDG_CONFIG_DIRS`, so a Zethro file holds only the values it changes; the panel takes the first `panel/default.xml` it finds whole. |
| LY-03 | The defaults shape a user's first session; a user's own settings, once saved, win (xfconf). |
| LY-04 | LightDM: `/etc/lightdm/lightdm.conf.d/50-zethro.conf` shows the user list, so the greeter offers the user card (Debian's `01_debian.conf` hides it), and names the `xfce` session. |
| LY-05 | The top bar: the workspace switcher with names at the left (it shows both workspaces; Xfce has no switcher that hides itself while one is in use); the motto in the centre as the fixed text of a clock plugin; sound and battery plugins at the right. The bottom panel: Whisker menu, window buttons (icons only, grouped), the tray and the clock. The network applet is a tray icon, so wired and wireless show in the bottom tray: a screen has one tray (V, the X system tray protocol gives the selection to one owner). |
| LY-06 | D03.1 sets the layout: sizes, positions, plugins, keys, workspaces, the login and session defaults. Colours, translucency, fonts, corners, shadows, the greeter's look, the Zethro mark in the menu and the motto from `design.zon` arrive with the theme (D03.2). |
| LY-07 | Blueman's applet and its mechanism are not part of the session at login (decision of the project owner, D10.12 item 6; E, the test host: the applet and the mechanism held memory with no Bluetooth device in use). `/etc/xdg/zethro/autostart/blueman.desktop`, a managed file of the step `desktop` (rule LY-07) ahead of Debian's `/etc/xdg/autostart/blueman.desktop` in `XDG_CONFIG_DIRS` (LY-02), carries `Hidden=true`, so the session does not start the applet; the package `blueman` stays in the list, and Bluetooth is set from its manager in the settings, which starts the mechanism on demand through D-Bus and the applet no sooner than the person starts it. The mechanism's unit `blueman-mechanism.service` is not enabled at boot either (decision of the project owner, D10.16, finding H-27 of the test host): the step `security` runs `systemctl disable` on it, never `mask`, so the bus activation named by `SystemdService=` of Debian's `org.blueman.Mechanism` file still starts it when the settings ask (V, `blueman` 2.4.4-1: the unit has no alias; its `[Install]` is `WantedBy=multi-user.target`). The doctor (R-SEC-04) fails on any enabled unit of Blueman. |
| LY-08 | The greeter does not start before stage 2 has finished (decision of the project owner, D10.12 item 3; E, the test host: a first login came while stage 2 still ran, before `/etc/xdg/zethro` existed, and xfconfd saved Debian's defaults into the home, which shadowed Zethro's layout from then on). `zethro-setup.service` stays before `display-manager.service` and `systemd-user-sessions.service` (03-installer ST-08), and the `apt` step lets no package start `lightdm` while it runs (03 ST-20). While it runs the screen shows one plain line, `Setting up Zethro OS, please wait`, by `plymouth display-message` before the tool starts, taken away when it ends; the Plymouth theme's message function draws it (BT-03). |
| LY-09 | The step `desktop` also seeds `/etc/skel/.config/xfce4/` with the files of LY-01, the panel as `xfconf/xfce-perchannel-xml/xfce4-panel.xml` and the others under their own names, so a home created at any moment, by `adduser` or by the installer's user step, starts with Zethro's layout and not Debian's (LY-03: the user's own settings, once saved, win). |
| LY-10 | The greeter's own session ends once the user's session is up (decision of the project owner, D10.12 item 5; E, the test host: the user `lightdm` kept its logind session, its user manager and its processes, 86 MiB, for as long as the desktop ran). `/etc/lightdm/lightdm.conf.d/50-zethro.conf` (LY-04) names `session-setup-script=/usr/lib/zethro/greeter-end`, a script of the package `zethro-setup`, which LightDM runs as root when the user has authenticated and before the session starts; it starts a background job that waits 5 seconds, so the hand-over is over, then ends the sessions of the user `lightdm` with `loginctl terminate-user lightdm`, and returns at once, so the login is never held. The script takes no argument and no input from the session (SC-01). |
| LY-11 | The Whisker menu's button, the left of the bottom panel, shows the icon `zethro-menu` and no title, in place of Xfce's logo (decisions of the project owner, D10.12 item 12 and D10.16). The icon is the Zethro propeller of five blades in the design sheet's colours, a hicolor icon named `zethro-menu`: the files `/usr/share/icons/hicolor/<N>x<N>/apps/zethro-menu.png` for N of 16, 22, 24, 32, 48, 64 and 128, and `/usr/share/icons/hicolor/scalable/apps/zethro-menu.svg`, managed files of the step `desktop` (rule LY-11) from `conf/icons/hicolor/`, without a header, since a binary has no comment syntax; the step refreshes the icon cache when it wrote one. `/etc/xdg/zethro/xfce4/panel/whiskermenu-7.rc`, a managed file of the step `desktop` (rule LY-11), names `button-icon=zethro-menu`, with the icon shown and the title hidden. On hover the button carries a ring in the accent colour: the GTK theme's CSS (sec. 2.1) holds a rule for the button of the menu, `#whiskermenu-button:hover`, an inset ring of 2 px in the accent colour; whether Whisker names its button so is H, on the first hardware check. |

## 2. Design sheet

The theme is generated from `theme/design.zon`; `zethro-theme` is built from it (R-DESK-05).
Character: serious and calm, in the manner of a workstation vendor of 2030; dark but never
pure black; violet as the identity colour, used sparingly; translucent surfaces with mild
gradients; no high-contrast green-on-black terminal aesthetic.

| Token | Dark (default) | Light |
|---|---|---|
| Background | `#15121F` (deep violet grey, not black) | `#F5F3FA` |
| Surface | `#1C1829` | `#FFFFFF` |
| Surface raised | `#262033` | `#ECE8F4` |
| Panel and menus | Surface at 88 percent opacity over a 24 px blur; a 1 px top line at `#3A3150` | Surface at 92 percent |
| Text | `#ECE8F4` | `#1E1A2B` |
| Text muted | `#A79FB8` | `#605873` |
| Accent | `#7B5CD6` (violet, toward blue; white text reads on it at 4.8 to 1) for focus, selection, links, buttons, the mark | `#5B3FBF` |
| Accent soft | `#7B5CD6` at 20 percent, for hover and selected rows | `#5B3FBF` at 12 percent |
| Warm second | `#E8B86D` (amber) for warnings and the installer's progress | `#A6711C` |
| Cool second | `#6FC3D6` (teal) for information and the terminal cursor | `#1F7F93` |
| Success, error | `#7FCB9A`, `#E27C86` | `#2E7D4F`, `#B8384A` |
| Border | `#332C45` | `#D9D3E6` |
| Gradients | Backgrounds may carry a 4 percent diagonal gradient from `#15121F` to `#1B1630`; never a stronger one | same, lighter |
| Radius | 10 px windows and cards, 6 px buttons, 4 px inputs | same |
| Type | Inter 10.5 pt for the interface, JetBrains Mono 10.5 pt for terminals and editors; headings Inter Medium | same |
| Spacing | 4 px grid; 8, 12, 16, 24 as the steps | same |
| Icons | Papirus Dark with the folder colour set to the accent | Papirus |
| Cursor | Adwaita, 24 px | same |
| Terminal | Background `#15121F`, foreground `#ECE8F4`, the 16 colours of `theme/terminal.zon` desaturated toward the palette; cursor teal; selection accent soft | - |

### 2.1 Identity and continuity

The Zethro mark is a golden spiral: five quarter arcs, each radius the previous one divided
by phi (1.618), first radius 26 on a 64 unit grid, stroke 5.2 with flat ends, no frame. The
five arcs take the palette in order from the outside: accent, cornflower (`#6D8FE8`, light
`#4F6FD0`), teal, amber, rose (the error colour). Files and rules are in `theme/mark/README.md`;
a mono version in `currentColor` serves below 22 px and the tray. The wordmark is `Zethro` in
Inter Medium with `OS` in muted. The mark appears at the same place and size at every step,
so the system is recognised from the first screen to the desktop. On the wallpaper the same
spiral is drawn once, large and at 16 percent opacity, in the upper right.

| Step | Skin |
|---|---|
| Boot menu of the installer image | Two menus, the same mark and palette (decision of the project owner, D06.1). UEFI boots GRUB: a GRUB theme, dark background with the gradient, the mark at the top left, entries in GRUB's bitmap font, highlight in accent soft, footer `Zethro OS <version>`. BIOS boots isolinux: `vesamenu` with a 640x480 background of the same gradient and mark, the entries in its own font, the highlight in accent and the title `Zethro OS <version>` |
| Boot menu of the installed system | The same GRUB theme, 3 s timeout (sec. 1 Boot), desktop edition |
| Debian installer (graphical) | The installer's banner replaced by Zethro's: the mark and the wordmark on the background colour, dark and light; the palette applied through the installer's GTK theme files, the progress bar in amber. The installer has no sidebar and no list of steps: it shows one question at a time under the banner (V, the GTK frontend of cdebconf in Debian 13.0), so there is none to rename (decision of the project owner, D06.1) |
| Boot (Plymouth) | The mark drawn arc by arc, outside in, once; messages in muted; no scrolling log unless Escape is pressed. Desktop edition, from the boot after stage 2, which installs it (03-installer ST-15) |
| Login | LightDM greeter: the wallpaper, a centred translucent card with the user name, the mark above it |
| Desktop | Wallpaper, panel, menus, windows per section 1 |
| Website | The same tokens; the mark as favicon and header |

| # | Rule |
|---|---|
| ID-01 | The mark and wordmark are SVG in `theme/mark/`, with a license; raster versions are generated at build time, never drawn by hand twice. |
| ID-02 | Every skin above is generated from `design.zon` by `tools/theme.zig`, so a colour change propagates to all of them in one commit. |
| ID-03 | The installer skin is tested by the screenshot cells of the matrix at the language, disk and progress screens (09-testing MX-16), from D08.2, on the server image of each firmware and from D10.1 also the desktop image on UEFI (decision of the project owner, D06.1; moved by decision of the project owner, D08.1). |
| BT-01 | `tools/theme.zig` also writes the installer skin under `zig-out/installer-skin/`: in `initrd/`, the tree of the second initrd of 03-installer IN-12, `usr/share/graphics/logo_installer.png` and `logo_installer_dark.png` (800x75, the size of Debian's banner, V) and the GTK 2 theme files `usr/share/themes/Clearlooks/gtk-2.0/gtkrc` (light) and `usr/share/themes/dark/gtk-2.0/gtkrc` (dark), the two themes the installer's GTK frontend loads (V); the banner carries the mark and the wordmark, `Zethro` in the text colour and `OS` in muted, Inter Medium, as `theme/mark/README.md` sets them; in `grub/`, the GRUB theme of the image; in `isolinux/`, `zethro.png`, the 640x480 background of `vesamenu`. The image builder packs `initrd/` and puts the rest in place (08-pipeline sec. 2). |
| BT-02 | GRUB themes use GNU Unifont, `GNU Unifont Regular 16`, the font Debian's signed GRUB carries in its own image, on the installer image and the installed system alike. Under Secure Boot that GRUB loads no font from a disk (V, E, D08.2: grub-efi-amd64-signed 2.12-9 printed `error: prohibited by secure boot policy.` for `font.pf2` and for a DejaVu Sans font built from the pool, and drew GRUB's text menu; with Secure Boot off the same image drew the theme in DejaVu Sans), so the DejaVu Sans font that the project owner chose (D06.1) is not used, and the menus look the same on every machine (builder decision, D08.2, confirmed by decision of the project owner, D10). The image's `grub.cfg` loads the font by its name, `unicode`, through GRUB's default font path, as Debian's own image does (V, its `grub.cfg`), which also brings the image's theme back under Secure Boot (E, D08.2: since D06.1 the product image's menu had been the text menu there). |
| BT-03 | `zethro-theme` carries the boot skins of the installed system: the GRUB theme in `usr/share/zethro/theme/grub/` (`theme.txt`, the background, the highlight pieces, the mark) and the Plymouth theme `usr/share/plymouth/themes/zethro/` (`zethro.plymouth`, `zethro.script` and one image per arc), a script theme of Plymouth's `script` plugin; it shows the passphrase prompt of an encrypted disk as a field of dots under the mark, and its text (messages, the prompt) is drawn by `plymouth-label` (02-base PK-19). Stage 2 puts them to use (03-installer ST-15). |
| BT-04 | The wordmark's font comes from the pool, never from the build machine: `tools/theme.zig` takes `fonts-inter` 4.1+ds-1 from the cache (`--font-deb`), checks it against its SHA-256 in `conf/packages/pool.lock` before reading it (SC-07), takes `Inter-Medium.otf` out of its `data.tar.xz` in memory, writes it to `zig-out/fonts/` with a fontconfig file that names that directory alone, and points fontconfig there for its own process (`FONTCONFIG_FILE`), so librsvg draws the text with that font and no other. Nothing is installed on the build machine (decision of the project owner, D06.1). |
| ID-04 | No Z monogram anywhere in the identity: not as a mark, icon, watermark or wallpaper motif. The letter has been a war marking since 2022 and the project will not carry it. The spiral is the only mark. |

| # | Rule |
|---|---|
| LK-01 | The GTK theme is Materia with the tokens above applied as overrides in `theme/gtk/`; no theme is written from scratch for 1.0 (limit L-05 of `docs/REQUIREMENTS.md`). V, D03.2: Debian 13 has no `materia-gtk-theme`; the base theme is the one `design.zon` names (TH-05). |
| LK-02 | Terminal colours: the 16-colour scheme in `theme/terminal.zon`, applied to xfce4-terminal, the console (`/etc/vconsole.conf` and the kernel console palette) and the editors, so text looks the same everywhere. |
| LK-03 | The wallpaper is an original Zethro design in `theme/wallpaper/`, provided at 1920x1080, 2560x1440 and 3840x2160, dark and light; SVG source kept. From D03.2 two sets from the project owner, each also at 1366x768 (TH-03). |
| LK-04 | Every image, icon and font ships with its license in `theme/LICENSES`. From D03.2: the wallpapers and icons CC BY-SA 4.0, the mark and wordmark all rights reserved, their use permitted only to identify Zethro OS (decision of the project owner). |
| LK-05 | Switching dark and light is one setting in the Appearance panel and takes effect without logging out. |
| LK-06 | Screenshots of the login screen, the desktop, the terminal, the file manager and the settings are produced by the matrix in QEMU and compared with the previous release by a person at every release (09-testing). |

### 2.2 Where the theme lives (D03.2)

| # | Rule |
|---|---|
| TH-01 | `tools/theme.zig` reads `theme/design.zon` and `theme/terminal.zon` and writes the tree of the package `zethro-theme` under `zig-out/theme/`: the GTK themes `Zethro-Dark` and `Zethro-Light` (`usr/share/themes/`, the overrides of `theme/gtk/` on the base theme of TH-05), the icon theme `Zethro` (`theme/icons/src/` filled from the tokens, the sizes of `theme/icons/README.md` and the scalable SVG), the mark at the sizes of `theme/mark/README.md`, the wallpapers of TH-03, the greeter settings `usr/share/lightdm/lightdm-gtk-greeter.conf.d/50-zethro.conf` (Login row of sec. 2.1: the wallpaper, the card, the mark as the user picture) and the xfconf defaults of the look, `xsettings.xml` (theme, icons, fonts, cursor) and `xfce4-terminal.xml` (LK-02), in `usr/share/zethro/theme/xdg/`, which the session fragment of LY-02 puts after `/etc/xdg/zethro` in `XDG_CONFIG_DIRS`. The same input gives the same bytes. |
| TH-02 | SVG becomes PNG through Debian's librsvg (`librsvg2-2`) and cairo (`libcairo2`), which the tool loads at run time (STANDARD LG-01: Debian C libraries, dynamically; on the build machine only). A wallpaper is drawn at 3840x2160 and reduced with a Lanczos-3 filter to 2560x1440, 1920x1080 and 1366x768. `theme/render.py` keeps the website's files (favicon, touch icon, lockups) until D09.1; it writes them to `theme/out/`, which git ignores (decision of the project owner, D03.2). |
| TH-03 | Wallpaper sets from the project owner: `theme/wallpaper/wallpaper-1.svg` (set 1, the default) and `wallpaper-2.svg` (set 2), described in `theme/wallpaper/README.md`; installed as `/usr/share/backgrounds/zethro/<set>/zethro-<set>-<W>x<H>.png`. At a user's graphical login the session fragment `57zethro-wallpaper` (LG-02 exception) sets set 1 on every connected output at the size nearest above the output's width, the largest when none is, unless the user has desktop settings already. Set 1 serves both variants; switching to light does not change the wallpaper (decision of the project owner, D03.2). |
| TH-04 | Dark is `Zethro-Dark`, light `Zethro-Light`; choosing one in Appearance applies at once (LK-05). Icons and window decorations stay as they are (limit L-06 of `docs/REQUIREMENTS.md`, decision of the project owner, D03.2). |
| TH-05 | The base theme is named in `design.zon`: `Orchis-Dark` and `Orchis-Light` of `orchis-gtk-theme`, the Material theme Debian 13 ships (Materia is not in Debian 13; decision of the project owner, D03.2 answers). Inter and JetBrains Mono are named by the settings and come from `fonts-inter` and `fonts-jetbrains-mono` in the pool of IN-07 (02-base PK-19). V, D04.1: the package installs both under `/usr/share/themes/`. |

## 3. Applications, one per job

| Job | Application |
|---|---|
| Terminal | xfce4-terminal with the Zethro profile |
| Files | Thunar with the archive plugin |
| Editor (graphical) | Lite XL with the Zethro colour scheme; Mousepad for quick edits |
| Browser | Firefox ESR, with the Zethro home page and no telemetry |
| Images, documents | Ristretto, Atril |
| Archives | File Roller |
| Calculator | Galculator |
| Settings | Xfce settings manager; Network Manager applet; Blueman's manager, its applet not started at login (LY-07); printers |
| Screenshots | xfce4-screenshooter |

No office suite, no media player, no mail client in the image: the user installs them with
apt in one line, which the user guide gives.

## 4. Resource budget

Idle after login, desktop edition: at most 800 MiB used, as R-BASE-03 measures it, and no
process above 2 percent CPU, measured by the doctor in the desktop matrix cell. Compositing
on; vsync on; no animation longer than 150 ms.

## 5. Revisions

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-10-15 | First version |
| 2 | 2026-10-18 | Documents review round 1 (`evidence/docs-review-1.md`). |
| 3 | 2026-10-18 | Documents review round 2 (`evidence/docs-review-2.md`). Panel without duplicates; GRUB font |
| 4 | 2026-10-18 | Section 1.1, where the layout lives (D03.1) |
| 5 | 2026-10-18 | Sec. 4 follows R-BASE-03 as decided by the project owner (D03.1) |
| 6 | 2026-10-18 | LY-01 Super+L with `light-locker`; LY-02 cites the LG-02 exception (D03.1 answers) |
| 7 | 2026-10-19 | LK-01, LK-03 notes; sec. 2.2, where the theme lives (D03.2) |
| 8 | 2026-10-23 | LK-04 licences; TH-02 `theme/out/` ignored; TH-03 set 1 in both variants; TH-04 limit L-06 (D03.2 answers) |
| 9 | 2026-10-23 | TH-05: Orchis and the fonts from the pool (D03.2 answers, in D04.1) |
| 10 | 2026-10-23 | Sec. 2.1: both boot menus, the installed system's menu, the installer's banner without a sidebar, Plymouth from the boot after stage 2; BT-01 to BT-03 (D06.1 decisions) |
| 11 | 2026-10-23 | The wordmark on the installer's banner; BT-04, its font from the pool; BT-02 and ID-03 to D08.1 (decisions of the project owner on D06.1) |
| 12 | 2026-10-29 | BT-02, GNU Unifont, the font Secure Boot allows, loaded by name; ID-03, the screenshot cells (D08.2) |
| 13 | 2026-10-29 | BT-02 confirmed; ID-03, the desktop's screenshot cell (D10 decisions) |
| 14 | 2026-11-02 | Sec. 3: Blueman's applet not started at login, LY-07 (D10.12 item 6, decision of the project owner) |
| 15 | 2026-11-02 | LY-08: the greeter after stage 2 with a progress line; LY-09: `/etc/skel` seeded (D10.12 item 3, decisions of the project owner) |
| 16 | 2026-11-02 | LY-10: the greeter's session ended once the user's is up (D10.12 item 5, decision of the project owner) |
| 17 | 2026-11-02 | LY-11: the menu button shows the Zethro OS mark with an accent ring on hover (D10.12 item 12, decision of the project owner) |
| 18 | 2026-11-03 | LY-11: the menu button shows the hicolor icon `zethro-menu`; LY-07: the mechanism not enabled at boot (D10.16, decisions of the project owner) |
