#!/usr/bin/env python3
"""Render the Zethro OS mark and icons to every size the system needs.

Interim renderer until tools/theme.zig takes over at D03.2 (ID-02). Reads the design
tokens below, fills the {{token}} placeholders of theme/icons/src/*.svg and theme/mark/*.svg,
and writes PNG sets, a favicon.ico, an Apple touch icon and the social lockup.

Usage: python3 theme/render.py [out_dir]      (default: theme/out)
Needs: cairosvg, Pillow.
"""
import io
import os
import sys
from pathlib import Path

import cairosvg
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "out"

# Design tokens, chapter 04 section 2. Dark first; light is the installer and the light theme.
TOKENS = {
    "dark": dict(bg="#15121F", surface="#1C1829", raised="#262033", fg="#ECE8F4", muted="#A79FB8",
                 accent="#7B5CD6", cf="#6D8FE8", amber="#E8B86D", teal="#6FC3D6", err="#E27C86", border="#332C45"),
    "light": dict(bg="#F5F3FA", surface="#FFFFFF", raised="#ECE8F4", fg="#1E1A2B", muted="#605873",
                  accent="#5B3FBF", cf="#4F6FD0", amber="#A6711C", teal="#1F7F93", err="#C9586A", border="#D9D3E6"),
}
# freedesktop hicolor sizes plus the large ones the boot menu, Plymouth and the website use.
ICON_SIZES = [16, 22, 24, 32, 48, 64, 128, 256, 512]
MARK_SIZES = ICON_SIZES + [1024]
PHI = 1.618


def fill(svg: str, variant: str) -> str:
    """Replace {{token}} placeholders with the variant's colours."""
    for k, v in TOKENS[variant].items():
        svg = svg.replace("{{" + k + "}}", v)
    return svg


def png(svg: str, size: int) -> bytes:
    return cairosvg.svg2png(bytestring=svg.encode(), output_width=size, output_height=size)


def write(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def mark_svg(colors, mirror=False, stroke=5.2) -> str:
    """The golden spiral: five quarter arcs, radius divided by phi at each turn (04-desktop 2.1)."""
    r, px, py, d, paths = 26.0, 6.0, 32.0, 0, []
    dirs = [[1, 1], [1, -1], [-1, -1], [-1, 1]] if mirror else [[1, -1], [1, 1], [-1, 1], [-1, -1]]
    for k in range(5):
        dx, dy = dirs[d]
        nx, ny = px + dx * r, py + dy * r
        paths.append(f'<path d="M{px:.1f} {py:.1f} A{r:.1f} {r:.1f} 0 0 {0 if mirror else 1} {nx:.1f} {ny:.1f}" '
                     f'fill="none" stroke="{colors[k]}" stroke-width="{stroke}"/>')
        px, py, r, d = nx, ny, r / PHI, (d + 1) % 4
    ty = -13 if mirror else 13
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">'
            f'<g transform="translate(5 {ty})">' + "".join(paths) + "</g></svg>")


def render_mark() -> None:
    for variant, t in TOKENS.items():
        cols = [t["accent"], t["cf"], t["teal"], t["amber"], t["err"]]
        svg = mark_svg(cols)
        for s in MARK_SIZES:
            write(OUT / "mark" / variant / f"zethro-mark-{s}.png", png(svg, s))
        # Mono in the text colour, for the tray and anything under 22 px.
        mono = mark_svg([t["fg"]] * 5)
        for s in (16, 22, 24, 32):
            write(OUT / "mark" / variant / f"zethro-mark-mono-{s}.png", png(mono, s))
    # Web: favicon.ico (16, 32, 48 from the dark set), Apple touch icon on a solid surface.
    dark = TOKENS["dark"]
    svg = mark_svg([dark["accent"], dark["cf"], dark["teal"], dark["amber"], dark["err"]])
    frames = [Image.open(io.BytesIO(png(svg, s))) for s in (16, 32, 48)]
    (OUT / "web").mkdir(parents=True, exist_ok=True)
    # Saved from the largest frame: Pillow drops every size above the image it saves from.
    frames[2].save(OUT / "web" / "favicon.ico", sizes=[(16, 16), (32, 32), (48, 48)], append_images=frames[:2])
    touch = Image.new("RGBA", (180, 180), dark["bg"])
    m = Image.open(io.BytesIO(png(svg, 132)))
    touch.alpha_composite(m, (24, 24))
    touch.save(OUT / "web" / "apple-touch-icon.png")
    for s in (192, 512):  # web app manifest
        bg = Image.new("RGBA", (s, s), dark["bg"])
        bg.alpha_composite(Image.open(io.BytesIO(png(svg, int(s * 0.72)))), (int(s * 0.14), int(s * 0.14)))
        bg.save(OUT / "web" / f"icon-{s}.png")
    lockup(OUT / "web" / "og-image.png", 1200, 630, "dark")
    lockup(OUT / "web" / "lockup-light.png", 1200, 630, "light")


def lockup(path: Path, w: int, h: int, variant: str) -> None:
    """Mark plus wordmark, centred: 'Zethro' in text colour, 'OS' in muted, Inter Medium."""
    t = TOKENS[variant]
    img = Image.new("RGBA", (w, h), t["bg"])
    draw = ImageDraw.Draw(img)
    font = ImageFont.truetype("/usr/share/fonts/opentype/inter/Inter-Medium.otf", int(h * 0.19))
    mark_size = int(h * 0.46)
    svg = mark_svg([t["accent"], t["cf"], t["teal"], t["amber"], t["err"]])
    m = Image.open(io.BytesIO(png(svg, mark_size)))
    gap = -int(mark_size * 0.08)  # the spiral ends 11 units short of its box, so the gap goes negative
    tw1 = draw.textlength("Zethro ", font=font)
    tw2 = draw.textlength("OS", font=font)
    total = mark_size + gap + tw1 + tw2
    x = int((w - total) / 2)
    y = int((h - mark_size) / 2)
    img.alpha_composite(m, (x, y))
    ty = y + mark_size / 2 - font.size * 0.62
    draw.text((x + mark_size + gap, ty), "Zethro ", font=font, fill=t["fg"])
    draw.text((x + mark_size + gap + tw1, ty), "OS", font=font, fill=t["muted"])
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)


def render_core() -> None:
    """The Core mark (three blades) at the same sizes, from theme/mark/core/."""
    src = ROOT / "mark" / "core"
    for name in ("zethro-core", "zethro-core-light", "zethro-core-tri"):
        svg = (src / f"{name}.svg").read_text()
        for s in MARK_SIZES:
            write(OUT / "core" / f"{name}-{s}.png", png(svg, s))


def render_icons() -> None:
    for src in sorted((ROOT / "icons" / "src").glob("*.svg")):
        raw = src.read_text()
        for variant in TOKENS:
            svg = fill(raw, variant)
            write(OUT / "icons" / variant / "scalable" / f"zethro-{src.stem}.svg", svg.encode())
            for s in ICON_SIZES:
                write(OUT / "icons" / variant / f"{s}x{s}" / f"zethro-{src.stem}.png", png(svg, s))


if __name__ == "__main__":
    render_mark()
    render_core()
    render_icons()
    n = sum(1 for _ in OUT.rglob("*") if _.is_file())
    print(f"{n} files in {OUT}")
