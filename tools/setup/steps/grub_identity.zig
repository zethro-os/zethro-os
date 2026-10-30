// SPDX-License-Identifier: Apache-2.0
//! The names of 03-installer ST-18, kept by the step `grub` before its `update-grub`:
//! `/etc/os-release` and `/etc/issue`, each in place of Debian's, which is diverted, and the
//! login message `/etc/motd.d/zethro`, all with the version of the installed `zethro-setup`.
//!
//! Invariants: Debian's files are diverted, never edited (CF-04); the version passes
//! `pkglist.validVersion` before it is written; `dpkg-divert` by argument vector.

const std = @import("std");
const step = @import("../step.zig");
const identity = @import("../identity.zig");
const pkglist = @import("../../pkglist.zig");

pub const os_release_path = "etc/os-release";
pub const issue_path = "etc/issue";
pub const motd_path = "etc/motd.d/zethro";
const diverted_paths = [_][]const u8{ "/etc/os-release", "/etc/issue" };

fn version(c: *step.Ctx) ![]const u8 {
    const out = try c.must(&.{ "dpkg-query", "-W", "-f=${Version}", "zethro-setup" });
    const v = std.mem.trim(u8, out.stdout, " \n");
    if (!pkglist.validVersion(v)) return error.BadVersion;
    return v;
}

fn text(c: *step.Ctx, comptime f: anytype, v: []const u8) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(c.arena);
    try f(&out.writer, v);
    return out.written();
}

fn osRelease(c: *step.Ctx, v: []const u8) !step.Managed {
    const body = try text(c, identity.osRelease, v);
    return .{ .path = os_release_path, .rule = "ST-18", .body = body };
}

pub fn diverted(c: *step.Ctx, path: []const u8) !bool {
    const out = try c.run(&.{ "dpkg-divert", "--listpackage", path });
    return out.ok and std.mem.eql(u8, std.mem.trim(u8, out.stdout, " \n"), "zethro-setup");
}

pub fn divert(c: *step.Ctx, path: []const u8) !void {
    const to = try std.fmt.allocPrint(c.arena, "{s}.debian", .{path});
    const argv = [_][]const u8{
        "dpkg-divert", "--package", "zethro-setup", "--divert", to, "--rename", path,
    };
    _ = try c.must(&argv);
}

fn same(c: *step.Ctx, path: []const u8, want: []const u8) !bool {
    const have = try c.read(path) orelse return false;
    return std.mem.eql(u8, have, want);
}

pub fn current(c: *step.Ctx) !bool {
    for (diverted_paths) |p| if (!try diverted(c, p)) return false;
    const v = try version(c);
    if (!try step.current(c, try osRelease(c, v))) return false;
    if (!try same(c, issue_path, try text(c, identity.issue, v))) return false;
    return same(c, motd_path, try text(c, identity.motd, v));
}

pub fn apply(c: *step.Ctx) !void {
    for (diverted_paths) |p| if (!try diverted(c, p)) try divert(c, p);
    const v = try version(c);
    try step.install(c, try osRelease(c, v));
    try step.writeAtomic(c, issue_path, try text(c, identity.issue, v), 0o644, null);
    try step.writeAtomic(c, motd_path, try text(c, identity.motd, v), 0o644, null);
}
