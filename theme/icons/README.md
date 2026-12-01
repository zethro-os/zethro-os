# Zethro OS icons

Seventeen application and status icons: archive, calc, editor, files, image, lan, mail,
power, settings, shield, sound, term, trash, update, web, wifi, zig. Style: rounded forms,
a soft top highlight, a short drop shadow, the accent for the active element and one teal
or amber detail each. Business, not toy; readable at 16 px.

`src/*.svg` are the sources on a 48 unit grid with `{{token}}` colour placeholders.
`tools/theme.zig` (`zig build theme`) fills them from the dark colours of
`theme/design.zon` and renders them at 16, 22, 24, 32, 48, 64, 128, 256 and 512 px plus
the scalable SVG into `usr/share/icons/Zethro/` of `zethro-theme`, laid out for a
freedesktop icon theme (`index.theme`; 04-desktop TH-01, TH-02). The theme inherits
Papirus-Dark, so everything not drawn here falls through to Papirus with the accent folder
colour (LK-01). The icons stay dark in the light variant (TH-04, limit L-06).
