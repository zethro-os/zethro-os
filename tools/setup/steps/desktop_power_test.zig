// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Test of the desktop's power defaults (07 HD-20, H-49): the lid suspends on battery and on
//! mains, the screen locks on the way to sleep, the screen blanks and locks after 10 minutes,
//! and a locker is installed and not hidden. Kept apart from `desktop.zig` (STANDARD CS-04).

const std = @import("std");
const desktop = @import("desktop.zig");

const testing = std.testing;
const list = @embedFile("list_desktop");

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

test "HD-20: lid close suspends on battery and mains, the lock on sleep, blank at 10 minutes" {
    const p = desktop.power.body;
    try testing.expectEqualStrings("HD-20", desktop.power.rule);
    try testing.expect(has(p, "<channel name=\"xfce4-power-manager\""));
    const want = [_][]const u8{
        "name=\"lid-action-on-battery\" type=\"uint\" value=\"1\"",
        "name=\"lid-action-on-ac\" type=\"uint\" value=\"1\"",
        "name=\"logind-handle-lid-switch\" type=\"bool\" value=\"false\"",
        "name=\"lock-screen-suspend-hibernate\" type=\"bool\" value=\"true\"",
        "name=\"dpms-enabled\" type=\"bool\" value=\"true\"",
        "name=\"dpms-on-ac-sleep\" type=\"uint\" value=\"10\"",
        "name=\"dpms-on-battery-sleep\" type=\"uint\" value=\"10\"",
    };
    for (want) |w| try testing.expect(has(p, w));
    var found: usize = 0;
    for (desktop.files) |m| found += @intFromBool(std.mem.eql(u8, m.body, p));
    try testing.expectEqual(@as(usize, 2), found);
}

test "HD-20: a locker is installed, and nothing of Zethro's hides its autostart entry" {
    try testing.expect(has(list, "\nlight-locker  #"));
    for (desktop.files) |m| try testing.expect(!has(m.path, "autostart/light-locker"));
}
