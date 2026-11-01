-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 George Vasilache <george@zethro.pro>
-- Zethro colour scheme for Lite XL (05-shell-tools ED-03): the dark colours of
-- theme/design.zon and the selection and palette of theme/terminal.zon (04-desktop LK-02).
local style = require "core.style"
local common = require "core.common"

style.background = { common.color "#15121F" }      -- bg
style.background2 = { common.color "#1C1829" }     -- surface: tree view
style.background3 = { common.color "#262033" }     -- raised: command view
style.text = { common.color "#A79FB8" }            -- muted
style.caret = { common.color "#6FC3D6" }           -- teal, the terminal's cursor
style.accent = { common.color "#ECE8F4" }          -- fg
style.dim = { common.color "#4A4260" }             -- palette 8
style.divider = { common.color "#332C45" }         -- border
style.selection = { common.color "#292144" }       -- the terminal's selection
style.line_number = { common.color "#4A4260" }
style.line_number2 = { common.color "#A79FB8" }
style.line_highlight = { common.color "#1C1829" }
style.scrollbar = { common.color "#332C45" }
style.scrollbar2 = { common.color "#7B5CD6" }      -- accent
style.scrollbar_track = { common.color "#1C1829" }
style.nagbar = { common.color "#E27C86" }          -- err
style.nagbar_text = { common.color "#15121F" }
style.nagbar_dim = { common.color "rgba(0, 0, 0, 0.45)" }
style.drag_overlay = { common.color "rgba(255, 255, 255, 0.1)" }
style.drag_overlay_tab = { common.color "#7B5CD6" }
style.good = { common.color "#7FCB9A" }            -- success
style.warn = { common.color "#E8B86D" }            -- amber
style.error = { common.color "#E27C86" }
style.modified = { common.color "#6D8FE8" }        -- cf

style.syntax["normal"] = { common.color "#ECE8F4" }
style.syntax["symbol"] = { common.color "#ECE8F4" }
style.syntax["comment"] = { common.color "#A79FB8" }
style.syntax["keyword"] = { common.color "#A58BE6" }   -- palette 5
style.syntax["keyword2"] = { common.color "#6D8FE8" }
style.syntax["number"] = { common.color "#E8B86D" }
style.syntax["literal"] = { common.color "#E8B86D" }
style.syntax["string"] = { common.color "#7FCB9A" }
style.syntax["operator"] = { common.color "#6FC3D6" }
style.syntax["function"] = { common.color "#6FC3D6" }

return style
