// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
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
    // ST-18: Debian's own file; /etc/os-release names Zethro OS.
    const os = try c.read("usr/lib/os-release") orelse return error.NotDebian13;
    if (!hasLine(os, "ID=debian") or !hasLine(os, "VERSION_ID=\"13\"")) return error.NotDebian13;
    const arch = try c.must(&.{ "dpkg", "--print-architecture" });
    if (!std.mem.eql(u8, std.mem.trim(u8, arch.stdout, " \n"), "amd64")) return error.NotAmd64;
    const df = try c.must(&.{ "df", "--output=avail", "-B1", c.root_path });
    if (try lastNumber(df.stdout) < min_free) return error.NoSpace;
    const text = try c.read(edition_path) orelse
        return if (c.requested != null) false else error.NoEdition;
    const edition = std.meta.stringToEnum(step.Edition, std.mem.trimEnd(u8, text, "\n")) orelse
        return error.BadEdition;
    if (c.requested) |r| if (r != edition) return error.EditionMismatch;
    c.edition = edition;
    return true;
}

pub const edition_path = "etc/zethro/edition";
pub const stage_path = "etc/zethro/stage";

fn hasLine(text: []const u8, want: []const u8) bool {
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |line| if (std.mem.eql(u8, line, want)) return true;
    return false;
}

/// The number on the last line of `df --output=avail`.
fn lastNumber(text: []const u8) !u64 {
    const trimmed = std.mem.trim(u8, text, " \n");
    const start = if (std.mem.lastIndexOfScalar(u8, trimmed, '\n')) |i| i + 1 else 0;
    return std.fmt.parseUnsigned(u64, std.mem.trim(u8, trimmed[start..], " "), 10);
}

/// Writes the edition and stage files from `--edition`.
pub fn apply(c: *step.Ctx) !void {
    const edition = c.requested orelse return error.NoEdition;
    try step.writeAtomic(c, stage_path, "1\n", 0o644, null);
    const text = if (edition == .server) "server\n" else "desktop\n";
    try step.writeAtomic(c, edition_path, text, 0o644, null);
    c.edition = edition;
}

const testing = std.testing;
const fake = @import("../fake.zig");

fn debian13(t: *fake.Root) !void {
    try t.write("usr/lib/os-release", "PRETTY_NAME=\"Debian GNU/Linux 13 (trixie)\"\n" ++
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

test "check reads Debian's own os-release: a system named Zethro OS passes (ST-18)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try debian13(t);
    try t.write("etc/os-release", "NAME=\"Zethro OS\"\nID=zethro\nID_LIKE=debian\n");
    try t.write("etc/zethro/edition", "server\n");
    try testing.expect(try check(&t.ctx));
}

test "check refuses another release, another architecture, too little space" {
    var t = try fake.Root.init();
    defer t.deinit();
    try debian13(t);
    try t.write("etc/zethro/edition", "server\n");
    try t.write("usr/lib/os-release", "ID=debian\nVERSION_ID=\"12\"\n");
    try testing.expectError(error.NotDebian13, check(&t.ctx));
    try t.write("usr/lib/os-release", "ID=ubuntu\nVERSION_ID=\"13\"\n");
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
