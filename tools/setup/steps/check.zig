// SPDX-License-Identifier: BSD-2-Clause
//! Step 1 `check` of 03-installer sec. 3: Debian 13 on amd64, free space, and the edition
//! file of IN-03, which it reads into the context. On a system without that file, the
//! edition given with `--edition` is written with stage `1` (ST-08, R-INST-04); without
//! either, the run stops.
//!
//! Invariants: the edition file holds `desktop` or `server` and nothing else (SC-02); the
//! step writes only the two files of IN-03, and only when the edition file is absent.

const std = @import("std");
const step = @import("../step.zig");

/// Free space the steps of D02.1 need on `/` (03 sec. 3 step 1, disk space): the pool
/// unpacked with room to spare.
pub const min_free = 1 << 30;

pub const step_def: step.Step = .{ .name = "check", .check = check, .apply = apply };

/// Fails when the system is not one `zethro-setup` serves; true when the edition is known.
pub fn check(c: *step.Ctx) !bool {
    _ = c;
    return error.NotImplemented;
}

/// Writes the edition and stage files from `--edition`.
pub fn apply(c: *step.Ctx) !void {
    _ = c;
    return error.NotImplemented;
}

const testing = std.testing;
const fake = @import("../fake.zig");

fn debian13(t: *fake.Root) !void {
    try t.write("etc/os-release", "PRETTY_NAME=\"Debian GNU/Linux 13 (trixie)\"\n" ++
        "ID=debian\nVERSION_ID=\"13\"\n");
    try t.fake.on("dpkg --print-architecture", .{ .ok = true, .stdout = "amd64\n", .stderr = "" });
    try t.fake.on("df ", .{ .ok = true, .stdout = "     Avail\n10737418240\n", .stderr = "" });
}

test "check reads the edition of a stage-1 system" {
    var t = try fake.Root.init();
    defer t.deinit();
    try debian13(t);
    try t.write("etc/zethro/edition", "desktop\n");
    try testing.expect(try check(&t.ctx));
    try testing.expectEqual(step.Edition.desktop, t.ctx.edition);
}

test "check refuses another release, another architecture, too little space" {
    var t = try fake.Root.init();
    defer t.deinit();
    try debian13(t);
    try t.write("etc/zethro/edition", "server\n");
    try t.write("etc/os-release", "ID=debian\nVERSION_ID=\"12\"\n");
    try testing.expectError(error.NotDebian13, check(&t.ctx));
    try t.write("etc/os-release", "ID=ubuntu\nVERSION_ID=\"13\"\n");
    try testing.expectError(error.NotDebian13, check(&t.ctx));
    try debian13(t);
    try t.fake.on("dpkg --print-architecture", .{ .ok = true, .stdout = "arm64\n", .stderr = "" });
    try testing.expectError(error.NotAmd64, check(&t.ctx));
    try debian13(t);
    try t.fake.on("df ", .{ .ok = true, .stdout = "     Avail\n1000\n", .stderr = "" });
    try testing.expectError(error.NoSpace, check(&t.ctx));
}

test "check refuses a bad edition file and a different --edition" {
    var t = try fake.Root.init();
    defer t.deinit();
    try debian13(t);
    try t.write("etc/zethro/edition", "workstation\n");
    try testing.expectError(error.BadEdition, check(&t.ctx));
    try t.write("etc/zethro/edition", "server\n");
    t.ctx.requested = .desktop;
    try testing.expectError(error.EditionMismatch, check(&t.ctx));
}

test "a stock system: no edition file stops the run, --edition writes it" {
    var t = try fake.Root.init();
    defer t.deinit();
    try debian13(t);
    try testing.expectError(error.NoEdition, check(&t.ctx));
    t.ctx.requested = .server;
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expectEqualStrings("server\n", (try t.ctx.read("etc/zethro/edition")).?);
    try testing.expectEqualStrings("1\n", (try t.ctx.read("etc/zethro/stage")).?);
    try testing.expect(try check(&t.ctx));
}
