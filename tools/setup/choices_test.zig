// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `choices.zig` (03-installer IN-14, ST-16; 02-base PK-06), kept apart so each
//! file stays within STANDARD CS-04.

const std = @import("std");
const choices = @import("choices.zig");
const fake = @import("fake.zig");

const testing = std.testing;

test "parse: one name a line, comments and blank lines aside; nothing is none" {
    const none = try choices.parse("", .server);
    try testing.expectEqual(@as(usize, 0), none.count());
    const s = try choices.parse("# chosen at install\nusbguard\n\nauditd\nstrict\n", .server);
    try testing.expect(s.contains(.usbguard) and s.contains(.auditd) and s.contains(.strict));
    const d = try choices.parse("auditd\n", .desktop);
    try testing.expect(d.contains(.auditd) and !d.contains(.usbguard));
}

test "parse refuses an unknown name, a repeated one, and strict on the desktop" {
    const bad = [_][]const u8{
        "usbguard\nusbguard\n",
        "selinux\n",
        "usbguard auditd\n",
        " usbguard\n",
        "auditd;reboot\n",
    };
    for (bad) |b| try testing.expectError(error.BadOptions, choices.parse(b, .server));
    try testing.expectError(error.BadOptions, choices.parse("strict\n", .desktop));
}

test "read: no file is no option; the file of the system otherwise" {
    var t = try fake.Root.init();
    defer t.deinit();
    try testing.expectEqual(@as(usize, 0), (try choices.read(&t.ctx)).count());
    try t.write(choices.path, "usbguard\n");
    try testing.expect((try choices.read(&t.ctx)).contains(.usbguard));
    try testing.expectEqualStrings("etc/zethro/options", choices.path);
}

test "packages: those of options.list the chosen options need, in list order (PK-06)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    var all: choices.Set = .full;
    const names = try choices.packages(a.allocator(), all);
    try testing.expectEqual(@as(usize, 2), names.len);
    try testing.expectEqualStrings("usbguard", names[0]);
    try testing.expectEqualStrings("auditd", names[1]);
    all.remove(.usbguard);
    const one = try choices.packages(a.allocator(), all);
    try testing.expectEqual(@as(usize, 1), one.len);
    try testing.expectEqualStrings("auditd", one[0]);
    // The strict profile is settings alone.
    var strict: choices.Set = .empty;
    strict.insert(.strict);
    try testing.expectEqual(@as(usize, 0), (try choices.packages(a.allocator(), strict)).len);
}
