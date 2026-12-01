// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The administrators of 03-installer ST-10: members of `sudo` with a user ID from 1000, read
//! from `/etc/group` and `/etc/passwd` below the root, for the shell step and the doctor.
//!
//! Invariants: a user name passes the allow-list of Debian's default `NAME_REGEX`, a home
//! is an absolute path without `..` (SC-02); entries that fail are skipped, never used.

const std = @import("std");
const step = @import("step.zig");

pub const User = struct { name: []const u8, uid: u32, home: []const u8, shell: []const u8 };

/// The administrators, in the order of the `sudo` line. Strings borrow from the arena.
pub fn admins(c: *step.Ctx) ![]const User {
    var out: std.ArrayList(User) = .empty;
    const group = try c.read("etc/group") orelse return out.items;
    const passwd = try c.read("etc/passwd") orelse return out.items;
    const members = field(group, "sudo", 3) orelse return out.items;
    var it = std.mem.splitScalar(u8, members, ',');
    while (it.next()) |name| {
        if (!validName(name)) continue;
        const uid = std.fmt.parseUnsigned(u32, field(passwd, name, 2) orelse continue, 10) catch
            continue;
        const home = field(passwd, name, 5) orelse continue;
        const shell = field(passwd, name, 6) orelse continue;
        if (uid < 1000 or home.len < 2 or home[0] != '/' or std.mem.indexOf(u8, home, "..") != null)
            continue;
        try out.append(c.arena, .{ .name = name, .uid = uid, .home = home, .shell = shell });
    }
    return out.items;
}

/// Field `index` (0-based, colon-separated) of the line of `text` whose first field is `name`.
fn field(text: []const u8, name: []const u8, index: usize) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var f = std.mem.splitScalar(u8, line, ':');
        if (!std.mem.eql(u8, f.next() orelse continue, name)) continue;
        var i: usize = 1;
        while (f.next()) |v| : (i += 1) if (i == index) return v;
        return null;
    }
    return null;
}

/// Debian's default `NAME_REGEX`, `^[a-z][-a-z0-9_]*$`, at most 32 bytes.
fn validName(s: []const u8) bool {
    if (s.len == 0 or s.len > 32 or !std.ascii.isLower(s[0])) return false;
    for (s) |c| if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and c != '-' and c != '_')
        return false;
    return true;
}

const testing = std.testing;
const fake = @import("fake.zig");

test "admins: sudo members from uid 1000 with a safe home; others skipped" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write("etc/group", "root:x:0:\nsudo:x:27:tester,daemon,odd;name,nohome\n");
    try t.write("etc/passwd", "root:x:0:0:root:/root:/bin/bash\n" ++
        "daemon:x:1:1:daemon:/usr/sbin:/usr/sbin/nologin\n" ++
        "tester:x:1000:1000:Test User:/home/tester:/bin/bash\n" ++
        "nohome:x:1001:1001::../x:/bin/bash\n");
    const a = try admins(&t.ctx);
    try testing.expectEqual(@as(usize, 1), a.len);
    try testing.expectEqualStrings("tester", a[0].name);
    try testing.expectEqual(@as(u32, 1000), a[0].uid);
    try testing.expectEqualStrings("/home/tester", a[0].home);
    try testing.expect(std.mem.endsWith(u8, a[0].shell, "bash"));
}

test "admins: no sudo line, no administrators" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write("etc/group", "root:x:0:\n");
    try t.write("etc/passwd", "root:x:0:0:root:/root:/bin/bash\n");
    try testing.expectEqual(@as(usize, 0), (try admins(&t.ctx)).len);
}
