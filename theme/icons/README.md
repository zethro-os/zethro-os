# Zethro OS icons

Seventeen application and status icons: archive, calc, editor, files, image, lan, mail,
power, settings, shield, sound, term, trash, update, web, wifi, zig. Style: rounded forms,
a soft top highlight, a short drop shadow, the accent for the active element and one teal
or amber detail each. Business, not toy; readable at 16 px.

`src/*.svg` are the sources on a 48 unit grid with `{{token}}` colour placeholders.
`theme/render.py` fills them from the design tokens and renders dark and light sets at
16, 22, 24, 32, 48, 64, 128, 256 and 512 px plus the scalable SVG into `theme/out/icons/`,
laid out for a freedesktop icon theme (`index.theme`). The theme inherits Papirus-Dark, so
everything not drawn here falls through to Papirus with the accent folder colour (LK-01).

Rendering moves to `tools/theme.zig` at D03.2 (ID-02); the sources and sizes stay.
