// SPDX-License-Identifier: BSD-2-Clause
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
    _ = c;
    return error.NotImplemented;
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
