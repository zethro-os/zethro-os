// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The mounts of 07-security HD-07, part of the hardening of step 6 `security`
//! (`hardening.zig`; 03-installer ST-14): the `proc` group with its members, the block of
//! `/etc/fstab` for `/dev/shm` and `/proc`, and the remount that applies both at once.
//!
//! Invariants: `/etc/fstab` keeps every line but the block this module writes, after the
//! comment that names HD-07, and is replaced only after `findmnt --verify` accepted it (ST-02).

const std = @import("std");
const step = @import("../step.zig");
const users = @import("../users.zig");

pub const fstab = "etc/fstab";
/// HD-07: the comment that opens the block of `/etc/fstab` this module owns.
pub const fstab_mark = "# zethro-setup 07-security HD-07: /dev/shm and /proc; edit " ++
    "/etc/zethro/local/fstab instead";

/// The block for a `proc` group of ID `gid`.
pub fn fstabBlock(c: *step.Ctx, gid: u32) ![]const u8 {
    const lines = "{s}\n" ++
        "tmpfs /dev/shm tmpfs rw,nosuid,nodev,noexec,mode=1777 0 0\n" ++
        "proc /proc proc rw,nosuid,nodev,noexec,relatime,hidepid=2,gid={d} 0 0\n";
    return std.fmt.allocPrint(c.arena, lines, .{ fstab_mark, gid });
}

/// `text` without the HD-07 block, then the block for `gid`.
pub fn fstabText(c: *step.Ctx, text: []const u8, gid: u32) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(c.arena);
    var lines = std.mem.splitScalar(u8, std.mem.trimEnd(u8, text, "\n"), '\n');
    var skip: usize = 0;
    while (lines.next()) |line| {
        if (std.mem.eql(u8, line, fstab_mark)) {
            skip = 2;
            continue;
        }
        if (skip > 0) {
            skip -= 1;
            continue;
        }
        try out.writer.print("{s}\n", .{line});
    }
    try out.writer.writeAll(try fstabBlock(c, gid));
    return out.written();
}

fn findmnt(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "findmnt", "--verify", "--tab-file", candidate });
}

/// The ID of the group `proc`, or null.
pub fn procGid(c: *step.Ctx) !?u32 {
    const group = try c.read("etc/group") orelse return null;
    var lines = std.mem.splitScalar(u8, group, '\n');
    while (lines.next()) |line| {
        var f = std.mem.splitScalar(u8, line, ':');
        if (!std.mem.eql(u8, f.first(), "proc")) continue;
        _ = f.next();
        return std.fmt.parseUnsigned(u32, f.next() orelse return null, 10) catch null;
    }
    return null;
}

/// The members of `proc` that HD-07 asks for: the administrators and, on the desktop, polkit.
fn procMembers(c: *step.Ctx) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (try users.admins(c)) |a| try out.append(c.arena, a.name);
    if (c.edition == .desktop) try out.append(c.arena, "polkitd");
    return out.items;
}

fn inGroup(c: *step.Ctx, user: []const u8) !bool {
    const group = try c.read("etc/group") orelse return false;
    var lines = std.mem.splitScalar(u8, group, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "proc:")) continue;
        const members = line[std.mem.lastIndexOfScalar(u8, line, ':').? + 1 ..];
        var it = std.mem.splitScalar(u8, members, ',');
        while (it.next()) |m| if (std.mem.eql(u8, m, user)) return true;
    }
    return false;
}

/// ST-14: the options of HD-07 on the running system, so they hold before the next boot.
fn remount(c: *step.Ctx, gid: u32) !void {
    _ = try c.must(&.{ "mount", "-o", "remount,nosuid,nodev,noexec", "/tmp" });
    _ = try c.must(&.{ "mount", "-o", "remount,nosuid,nodev,noexec", "/dev/shm" });
    const proc = try std.fmt.allocPrint(c.arena, "remount,hidepid=2,gid={d}", .{gid});
    _ = try c.must(&.{ "mount", "-o", proc, "/proc" });
}

pub fn check(c: *step.Ctx) !bool {
    const gid = try procGid(c) orelse return false;
    for (try procMembers(c)) |u| if (!try inGroup(c, u)) return false;
    const have = try c.read(fstab) orelse "";
    return std.mem.eql(u8, have, try fstabText(c, have, gid));
}

pub fn apply(c: *step.Ctx) !void {
    if (try procGid(c) == null) _ = try c.must(&.{ "groupadd", "--system", "proc" });
    for (try procMembers(c)) |u| {
        if (!try inGroup(c, u)) _ = try c.must(&.{ "usermod", "--append", "--groups", "proc", u });
    }
    const gid = try procGid(c) orelse return error.NoProcGroup;
    const have = try c.read(fstab) orelse "";
    const want = try fstabText(c, have, gid);
    if (!std.mem.eql(u8, have, want)) {
        try step.writeAtomic(c, fstab, want, 0o644, findmnt);
        try remount(c, gid);
    }
}

const testing = std.testing;
const fake = @import("../fake.zig");

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

test "fstab: the block replaces the old one, every other line stays" {
    var t = try fake.Root.init();
    defer t.deinit();
    const before = "UUID=1 / ext4 errors=remount-ro 0 1\n";
    const once = try fstabText(&t.ctx, before, 996);
    try testing.expect(std.mem.startsWith(u8, once, before ++ fstab_mark ++ "\n"));
    const proc = "\nproc /proc proc rw,nosuid,nodev,noexec,relatime,hidepid=2,gid=996 0 0\n";
    try testing.expect(has(once, proc));
    try testing.expect(has(once, "\ntmpfs /dev/shm tmpfs rw,nosuid,nodev,noexec,mode=1777 0 0\n"));
    try testing.expectEqualStrings(once, try fstabText(&t.ctx, once, 996));
    const moved = try fstabText(&t.ctx, once, 990);
    try testing.expect(has(moved, "gid=990") and !has(moved, "gid=996"));
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, moved, fstab_mark));
}
