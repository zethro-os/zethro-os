# Zethro OS mark

Five quarter arcs of a golden spiral. Each arc's radius is the previous one divided by
phi (1.618); the first radius is 26 on a 64 unit grid; stroke 5.2, flat ends. Colours in
order from the outside: accent, cornflower, teal, amber, rose (design sheet, chapter 04).

| File | Use |
|---|---|
| `zethro-mark.svg` | Dark surfaces: panel, boot menu, Plymouth, LightDM, website header |
| `zethro-mark-light.svg` | Light surfaces: installer skin, light theme, print |
| `zethro-mark-mono.svg` | Single colour via `currentColor`: tray, monochrome contexts |
| `zethro-mark-mirrored.svg` | Counter-clockwise twin, for the left of a wordmark when the spiral must open toward it |

Rules: never rotate, never add a frame, never change the colour order, never fewer than
five arcs. Minimum size 16 px; below 22 px use the mono file. The wordmark is Inter Medium,
"Zethro" in text colour and "OS" in muted, set so that the visible gap
between the spiral's outer arc and the Z is about 0.2 of the cap height; the mark's box is 2.4
times the cap height of the wordmark (`theme/render.py` has the numbers).

## Rendered sizes

`tools/theme.zig` (`zig build theme`) renders the mark into the tree of `zethro-theme`
(04-desktop TH-01, TH-02):

| Path | Content |
|---|---|
| `usr/share/zethro/theme/mark/zethro-mark-N.png` | Dark surfaces, N in 16, 22, 24, 32, 48, 64, 128, 256, 512, 1024 |
| `usr/share/zethro/theme/mark/zethro-mark-light-N.png` | Light surfaces, the same sizes |

Until D09.1, `theme/render.py` writes the website's files to `theme/out/`, which git ignores:

| Path | Content |
|---|---|
| `web/favicon.ico` | 16, 32 and 48 in one file |
| `web/apple-touch-icon.png` | 180 px on the dark background |
| `web/icon-192.png`, `web/icon-512.png` | Web app manifest icons on the dark background |
| `web/og-image.png` | 1200 x 630 lockup, dark, for link previews |
| `web/lockup-light.png` | 1200 x 630 lockup, light, for print and the installer |

## Core mark

The Zethro Core (the agent layer) has its own mark in `runtime/`: three curved blades
about a hub, 120 degrees apart, the turbine that the OS mark's spiral implies. Files:
`zethro-core.svg` (accent blades, teal hub), `-light.svg`, `-tri.svg` (accent,
cornflower and teal blades, text-colour hub, for the Core's own pages) and `-mono.svg`.
Same rules as the OS mark; the two are never shown side by side at the same size: the
Core mark is a component, so it sits at 0.7 of the OS mark where both appear.
