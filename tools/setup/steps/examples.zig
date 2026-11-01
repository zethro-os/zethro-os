// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Step 8 `examples` of 03-installer sec. 3 (05-shell-tools DV-01, R-TOOL-04; ST-13): the
//! package `zethro-examples` is installed. Step 2 installs it from the pool with the other
//! files of the lock; without a pool it comes from the configured sources, and when they
//! lack it the step fails and the next run tries again (ST-05).

const std = @import("std");
const step = @import("../step.zig");

pub const step_def: step.Step = .{ .name = "examples", .check = check, .apply = apply };

pub const package = "zethro-examples";

pub fn check(c: *step.Ctx) !bool {
    const out = try c.run(&.{ "dpkg-query", "-W", "-f=${db:Status-Status}", package });
    return out.ok and std.mem.eql(u8, out.stdout, "installed");
}

pub fn apply(c: *step.Ctx) !void {
    // ST-12: never complete an install by removing a package.
    _ = try c.must(&.{ "apt-get", "install", "-y", "--no-remove", package });
}

const testing = std.testing;
const fake = @import("../fake.zig");

test "installed: nothing to do" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("dpkg-query -W -f=${db:Status-Status} zethro-examples", "installed");
    try testing.expect(try check(&t.ctx));
}

test "absent: apt installs it without removing anything" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.refuse("dpkg-query", "dpkg-query: no packages found matching zethro-examples");
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(t.fake.called("apt-get install -y --no-remove zethro-examples"));
}

test "no source holds it: the step fails, the next run tries again (ST-05)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.refuse("apt-get install", "E: Unable to locate package zethro-examples");
    try testing.expectError(error.CommandFailed, apply(&t.ctx));
}
