// SPDX-License-Identifier: BSD-2-Clause
//! Unit tests of `theme_boot.zig` (04-desktop sec. 2.1), kept
//! apart so each file stays within STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const mod = @import("theme_boot.zig");
const arcOnly = mod.arcOnly;
const banner = mod.banner;
const gen = mod.gen;
const grubTheme = mod.grubTheme;
const gtkrc = mod.gtkrc;
const highlight = mod.highlight;
const isolinuxSkin = mod.isolinuxSkin;
const plymouthScript = @import("theme_plymouth.zig").script;
const plymouthTheme = @import("theme_plymouth.zig").theme;
const splash = mod.splash;
const version = mod.version;

const testing = std.testing;
const sheet = gen.sheet;

fn render(comptime f: anytype, args: anytype) ![]u8 {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    errdefer out.deinit();
    try @call(.auto, f, .{&out.writer} ++ args);
    return out.toOwnedSlice();
}

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

const mark_svg = @embedFile("theme_mark");

test "gtkrc: the palette of the variant, the progress bar in amber, the same bytes twice" {
    const d = try render(gtkrc, .{sheet.variants.dark});
    defer testing.allocator.free(d);
    try testing.expect(has(d, "  bg[NORMAL] = \"#15121F\"\n"));
    try testing.expect(has(d, "  fg[NORMAL] = \"#ECE8F4\"\n"));
    try testing.expect(has(d, "  bg[SELECTED] = \"#7B5CD6\"\n"));
    try testing.expect(has(d, "style \"zethro-progress\"\n{\n  bg[PRELIGHT] = \"#E8B86D\"\n"));
    try testing.expect(has(d, "class \"GtkProgressBar\" style \"zethro-progress\"\n"));
    const again = try render(gtkrc, .{sheet.variants.dark});
    defer testing.allocator.free(again);
    try testing.expectEqualStrings(d, again);
    const l = try render(gtkrc, .{sheet.variants.light});
    defer testing.allocator.free(l);
    try testing.expect(has(l, "  bg[NORMAL] = \"#F5F3FA\"\n"));
}

test "grubTheme: background, mark, DejaVu Sans, the footer with the version; a bad one refused" {
    const t = try render(grubTheme, .{ sheet.variants.dark, "0.6" });
    defer testing.allocator.free(t);
    try testing.expect(has(t, "desktop-image: \"background.png\"\n"));
    try testing.expect(has(t, "file = \"mark.png\""));
    try testing.expect(has(t, "item_font = \"DejaVu Sans Regular 16\""));
    try testing.expect(!has(t, "Unifont"));
    try testing.expectEqualStrings("dejavu-sans-16.pf2", mod.grub_font_file);
    try testing.expect(has(t, "selected_item_pixmap_style = \"select_*.png\""));
    try testing.expect(has(t, "text = \"Zethro OS 0.6\""));
    try testing.expect(has(t, "desktop-color: \"#15121F\""));
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try testing.expectError(
        error.BadVersion,
        grubTheme(&out.writer, sheet.variants.dark, "0.6\"x"),
    );
}

test "isolinuxSkin: resolution, background, the colours as ARGB" {
    const s = try render(isolinuxSkin, .{sheet.variants.dark});
    defer testing.allocator.free(s);
    try testing.expect(has(s, "menu resolution 640 480\nmenu background zethro.png\n"));
    try testing.expect(has(s, "menu color sel * #FFECE8F4 #FF7B5CD6 none\n"));
    try testing.expect(has(s, "menu color unsel * #FFA79FB8 #00000000 none\n"));
}

test "banner and splash: the mark nested, at the sizes of BT-01" {
    const b = try render(banner, .{ sheet.variants.dark, mark_svg });
    defer testing.allocator.free(b);
    try testing.expect(has(b, "width=\"800\" height=\"75\""));
    try testing.expect(has(b, "fill=\"#15121F\""));
    try testing.expect(has(b, "stroke=\"#7B5CD6\""));
    try testing.expect(!has(b, "<?xml"));
    // BT-01, BT-04: the wordmark, Zethro in the text colour, OS in muted, Inter Medium.
    try testing.expect(has(b, "font-family=\"Inter\" font-weight=\"500\""));
    try testing.expect(has(b, "fill=\"#ECE8F4\">Zethro <tspan fill=\"#A79FB8\">OS</tspan></text>"));
    const s = try render(splash, .{ sheet.variants.dark, mark_svg });
    defer testing.allocator.free(s);
    try testing.expect(has(s, "width=\"640\" height=\"480\""));
    try testing.expect(has(s, "stop-color=\"#1B1630\""));
}

test "arcOnly keeps one arc of five; the highlight is accent soft over the background" {
    for (0..5) |i| {
        const a = try render(arcOnly, .{ mark_svg, i });
        defer testing.allocator.free(a);
        try testing.expectEqual(@as(usize, 1), std.mem.count(u8, a, "<path"));
    }
    const colours = [_][]const u8{ "#7B5CD6", "#6D8FE8", "#6FC3D6", "#E8B86D", "#E27C86" };
    const first = try render(arcOnly, .{ mark_svg, 0 });
    defer testing.allocator.free(first);
    try testing.expect(has(first, colours[0]) and !has(first, colours[4]));
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try testing.expectError(error.BadMark, arcOnly(&out.writer, mark_svg, 5));
    // 20 percent of #7B5CD6 over #15121F.
    const h = try render(highlight, .{sheet.variants.dark});
    defer testing.allocator.free(h);
    try testing.expect(has(h, "fill=\"#292144\""));
}

test "plymouth: the script plugin, the arcs, messages and the passphrase field" {
    const t = try render(plymouthTheme, .{});
    defer testing.allocator.free(t);
    try testing.expect(has(t, "ModuleName=script\n"));
    try testing.expect(has(t, "ScriptFile=/usr/share/plymouth/themes/zethro/zethro.script\n"));
    const s = try render(plymouthScript, .{sheet.variants.dark});
    defer testing.allocator.free(s);
    try testing.expect(has(s, "Window.SetBackgroundTopColor(0.082, 0.071, 0.122);\n"));
    try testing.expect(has(s, "Image(\"arc\" + (i + 1) + \".png\")"));
    try testing.expect(has(s, "Plymouth.SetDisplayPasswordFunction(display_password_callback);"));
    try testing.expect(has(s, "Plymouth.SetMessageFunction(message_callback);"));
}
