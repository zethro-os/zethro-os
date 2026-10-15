# 04 Desktop and look

Specification chapter 4. Revision 1, 2026-10-15. Depends on: 01-overview, 02-base.

Xfce 4.20 (D-02), themed as Zethro (D-03). The goal: a mouse user is at home in one minute,
and the screen looks like it was designed this decade.

## 1. Layout

| Element | Setting |
|---|---|
| Panel | One, bottom, 40 px, dark, slightly translucent: application menu (Whisker) at the left with the Zethro mark; window buttons, icons only, grouped; at the right: tray, network, sound, power, clock (24 h, `Mon 15 Oct 21:40`) |
| Desktop | Wallpaper only; no icons by default; right click gives the application menu |
| Windows | Title bar with close, maximise, minimise at the right; 8 px rounded corners; thin 1 px border in the accent colour on the focused window; 12 px shadow |
| Workspaces | Two; switch with Ctrl+Alt+arrows; shown in the panel only when more than one is in use |
| Keyboard | Super opens the menu; Super+T terminal; Super+E files; Super+L lock; Print screenshot; Alt+Tab with previews |
| Login | LightDM with the GTK greeter in the Zethro theme: wallpaper, centred user card, session selector hidden unless several sessions exist |
| Boot | Plymouth with the Zethro mark on the dark background; GRUB menu in the same colours, 3 s timeout |
| Display | Fractional scaling available in the settings; the greeter follows the chosen scale |

## 2. Design sheet

The theme is generated from `theme/design.zon`; `zethro-theme` is built from it (R-DESK-05).

| Token | Dark (default) | Light |
|---|---|---|
| Background | `#0F1216` | `#F3F5F7` |
| Surface | `#161B21` | `#FFFFFF` |
| Surface raised | `#1D242C` | `#E9EDF1` |
| Text | `#E6EAEE` | `#1B2126` |
| Text muted | `#98A5AE` | `#56626C` |
| Accent | `#E39C70` (copper) | `#96481E` |
| Accent second | `#7BB9D6` (steel) | `#2A6282` |
| Success, warning, error | `#80C593`, `#E2BA5C`, `#E07A6A` | `#2C6A3D`, `#7D5800`, `#B23A2E` |
| Border | `#2F383E` | `#CDD5DA` |
| Radius | 8 px windows and cards, 6 px buttons, 4 px inputs | same |
| Type | Inter 10.5 pt for the interface, JetBrains Mono 10.5 pt for terminals and editors | same |
| Spacing | 4 px grid; 8, 12, 16, 24 as the steps | same |
| Icons | Papirus Dark with the folder colour set to the accent | Papirus |
| Cursor | Debian's default (Adwaita), 24 px | same |

The palette is the one of the Zethro architecture document, so every Zethro surface, from
the website to the terminal, shares it.

| # | Rule |
|---|---|
| LK-01 | The GTK theme is Materia with the tokens above applied as overrides in `theme/gtk/`; no theme is written from scratch for 1.0 (limit L-05). |
| LK-02 | Terminal colours: the 16-colour scheme in `theme/terminal.zon`, applied to xfce4-terminal, the console (`/etc/vconsole.conf` and the kernel console palette) and the editors, so text looks the same everywhere. |
| LK-03 | The wallpaper is an original Zethro design in `theme/wallpaper/`, provided at 1920x1080, 2560x1440 and 3840x2160, dark and light; SVG source kept. |
| LK-04 | Every image, icon and font ships with its license in `theme/LICENSES`. |
| LK-05 | Switching dark and light is one setting in the Appearance panel and takes effect without logging out. |
| LK-06 | Screenshots of the login screen, the desktop, the terminal, the file manager and the settings are produced by the matrix in QEMU and compared with the previous release by a person at every release (09-testing). |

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
| Settings | Xfce settings manager; Network Manager applet; Blueman; printers |
| Screenshots | xfce4-screenshooter |

No office suite, no media player, no mail client in the image: the user installs them with
apt in one line, which the user guide gives.

## 4. Resource budget

Idle after login, desktop edition, 2 CPUs, 4 GiB: at most 700 MiB used, no process above 2
percent CPU, measured by the matrix (R-BASE-03). Compositing on; vsync on; no animation
longer than 150 ms.
