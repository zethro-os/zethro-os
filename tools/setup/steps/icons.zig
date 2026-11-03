// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The icon of the Whisker menu's button (04-desktop LY-11, D10.16): `zethro-menu` in the
//! hicolor theme, one PNG for each of seven sizes and the scalable SVG, written by the step
//! `desktop` as managed files. They are binaries, so they carry no managed-file header.
//!
//! Invariants: each file reaches its place by the validated rename of ST-02.

const std = @import("std");
const step = @import("../step.zig");

const base = "usr/share/icons/hicolor/";

fn icon(comptime dir: []const u8, comptime ext: []const u8, comptime f: []const u8) step.Managed {
    return .{
        .path = base ++ dir ++ "/apps/zethro-menu." ++ ext,
        .rule = "LY-11",
        .body = f,
        .comment = .none,
    };
}

pub const files = [_]step.Managed{
    icon("16x16", "png", @embedFile("icon_menu_16")),
    icon("22x22", "png", @embedFile("icon_menu_22")),
    icon("24x24", "png", @embedFile("icon_menu_24")),
    icon("32x32", "png", @embedFile("icon_menu_32")),
    icon("48x48", "png", @embedFile("icon_menu_48")),
    icon("64x64", "png", @embedFile("icon_menu_64")),
    icon("128x128", "png", @embedFile("icon_menu_128")),
    icon("scalable", "svg", @embedFile("icon_menu_svg")),
};

/// True when `m` is one of the icon files.
pub fn isIcon(m: step.Managed) bool {
    return std.mem.startsWith(u8, m.path, base);
}

const testing = std.testing;
const desktop = @import("desktop.zig");

test "LY-11: the icon zethro-menu is in hicolor at seven sizes and scalable, in the files" {
    const sizes = [_][]const u8{ "16", "22", "24", "32", "48", "64", "128" };
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    try testing.expectEqual(sizes.len + 1, files.len);
    inline for (sizes, files[0..sizes.len]) |n, m| {
        const want = "usr/share/icons/hicolor/" ++ n ++ "x" ++ n ++ "/apps/zethro-menu.png";
        try testing.expectEqualStrings(want, m.path);
        try testing.expectEqualStrings("LY-11", m.rule);
        // The bytes are the PNG, with no managed-file header (a binary has no comment syntax).
        try testing.expect(std.mem.startsWith(u8, m.body, "\x89PNG\r\n\x1a\n"));
        try testing.expectEqual(step.Comment.none, m.comment);
        try testing.expectEqualStrings(m.body, try step.text(a.allocator(), m));
    }
    const svg = files[sizes.len];
    try testing.expectEqualStrings(base ++ "scalable/apps/zethro-menu.svg", svg.path);
    try testing.expect(has(svg.body, "<svg "));
    for (files) |m| {
        var found = false;
        for (desktop.files) |f| found = found or std.mem.eql(u8, f.path, m.path);
        try testing.expect(found);
    }
}

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}
