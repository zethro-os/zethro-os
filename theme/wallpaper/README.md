# Zethro OS wallpaper

Sources from the project owner for D03.2 (04-desktop TH-03). Two sets, the same spiral
geometry.

| File | Set | Content |
|---|---|---|
| `wallpaper-1.svg` | 1, default | Hypergraph of nodes and hulls in the five colours, lit spiral lower right |
| `wallpaper-2.svg` | 2 | Board with vacuum tubes, a GPU die, a lidded processor, traces; spiral as a lit trace |

`tools/theme.zig` (`zig build theme`) draws each at 3840x2160 and reduces it with a
Lanczos-3 filter to 2560x1440, 1920x1080 and 1366x768, into
`zig-out/theme/usr/share/backgrounds/zethro/<set>/zethro-<set>-<W>x<H>.png` (04 TH-02).
`zethro-theme` ships both sets; the session fragment `57zethro-wallpaper` selects set 1 at
the size that matches the screen (TH-03). No PNG enters git by hand.
