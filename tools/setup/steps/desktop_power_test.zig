// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Test of the desktop's power defaults (07 HD-20, H-49, H-50): logind suspends on lid close,
//! light-locker locks on every suspend, the screen blanks and locks after 10 minutes.
//! Kept apart from `desktop.zig` (STANDARD CS-04).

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
        "name=\"logind-handle-lid-switch\" type=\"bool\" value=\"true\"",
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

test "HD-20: logind suspends on lid close, on battery and on mains, not when docked" {
    const l = desktop.logind;
    try testing.expectEqualStrings("etc/systemd/logind.conf.d/zethro.conf", l.path);
    try testing.expectEqualStrings("HD-20", l.rule);
    const want = "[Login]\nHandleLidSwitch=suspend\nHandleLidSwitchExternalPower=suspend\n" ++
        "HandleLidSwitchDocked=ignore\n";
    try testing.expect(std.mem.endsWith(u8, l.body, want));
    try testing.expect(inFiles(l.path));
}

test "HD-20: light-locker autostarts locking on every suspend, ahead of Debian's entry" {
    const k = desktop.locker;
    try testing.expect(has(list, "\nlight-locker  #"));
    try testing.expectEqualStrings("etc/xdg/zethro/autostart/light-locker.desktop", k.path);
    try testing.expectEqualStrings("HD-20", k.rule);
    const exec = "\nExec=light-locker --lock-on-suspend --lock-after-screensaver=0 " ++
        "--no-late-locking\n";
    try testing.expect(has(k.body, "[Desktop Entry]\n"));
    try testing.expect(has(k.body, exec));
    try testing.expect(!has(k.body, "Hidden="));
    try testing.expect(inFiles(k.path));
}

fn inFiles(path: []const u8) bool {
    for (desktop.files) |m| if (std.mem.eql(u8, m.path, path)) return true;
    return false;
}
