// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `release publish` (08-pipeline RL-07): the staged document root copied into place below
//! the repository's document root, each file checked against `MANIFEST` before it lands,
//! written beside its target and renamed, the pool and the images first, the indexes of
//! `dists/` after them and `InRelease` last, so a client never sees an index that names a
//! file not yet there.
//!
//! Invariants: a path of `MANIFEST` passes `validPath` before it is joined to a directory
//! (SC-01); a file that differs at the same path outside `dists/` stops the run before
//! anything is written (RP-03); writes stay below the target (SC-11).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const sha256 = @import("sha256.zig");
const point_run = @import("point_run.zig");

pub const Ctx = point_run.Ctx;

pub const Entry = struct { hex: []const u8, path: []const u8 };

/// Relative, of `a-z A-Z 0-9 . _ + ~ -` and `/`, no empty, `.` or `..` part.
fn validPath(p: []const u8) bool {
    if (p.len == 0 or p.len > 255) return false;
    var parts = std.mem.splitScalar(u8, p, '/');
    while (parts.next()) |part| {
        const dots = std.mem.eql(u8, part, ".") or std.mem.eql(u8, part, "..");
        if (part.len == 0 or dots) return false;
        for (part) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(
            u8,
            "._+~-",
            c,
        ) == null)
            return false;
    }
    return true;
}

/// The lines of `MANIFEST`, `<64 hex>  <path>`, each path once.
pub fn parse(arena: std.mem.Allocator, text: []const u8) ![]Entry {
    var out: std.ArrayList(Entry) = .empty;
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |line| {
        if (line.len == 0) continue;
        if (line.len < 67 or !std.mem.eql(u8, line[64..66], "  ")) return error.BadManifest;
        for (line[0..64]) |c|
            if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return error.BadManifest;
        const p = line[66..];
        if (!validPath(p) or seen.contains(p)) return error.BadManifest;
        try seen.put(arena, p, {});
        try out.append(arena, .{ .hex = line[0..64], .path = p });
    }
    return out.items;
}

/// An index of `dists/`, which each release replaces.
pub fn replaceable(p: []const u8) bool {
    return std.mem.startsWith(u8, p, "dists/");
}

fn rank(p: []const u8) u8 {
    if (!replaceable(p)) return 0;
    if (std.mem.endsWith(u8, p, "/InRelease")) return 3;
    if (std.mem.endsWith(u8, p, "/Release")) return 2;
    return 1;
}

fn before(_: void, a: Entry, b: Entry) bool {
    const ra = rank(a.path);
    const rb = rank(b.path);
    if (ra != rb) return ra < rb;
    return std.mem.order(u8, a.path, b.path) == .lt;
}

/// RL-07: the order files land in.
pub fn order(entries: []Entry) void {
    std.mem.sort(Entry, entries, {}, before);
}

fn digestOf(c: Ctx, dir: Io.Dir, p: []const u8) !?[32]u8 {
    return sha256.file(c.gpa, c.io, dir, p) catch |err| switch (err) {
        error.FileNotFound => null,
        else => err,
    };
}

fn hexOf(e: Entry) ![32]u8 {
    var want: [32]u8 = undefined;
    _ = try std.fmt.hexToBytes(&want, e.hex);
    return want;
}

fn publishRelease(c: Ctx, from: []const u8, to: []const u8) !void {
    const cwd = Io.Dir.cwd();
    const manifest_path = try std.fs.path.join(c.arena, &.{ from, "MANIFEST" });
    const entries = try parse(
        c.arena,
        try cwd.readFileAlloc(c.io, manifest_path, c.arena, .limited(1 << 22)),
    );
    order(entries);
    var src = try cwd.openDir(c.io, try std.fs.path.join(c.arena, &.{ from, "repo" }), .{});
    defer src.close(c.io);
    try cwd.createDirPath(c.io, to);
    var dst = try cwd.openDir(c.io, to, .{});
    defer dst.close(c.io);
    // RP-03: nothing published changes, but the indexes; checked before anything lands.
    var present: usize = 0;
    for (entries) |e| if (try digestOf(c, dst, e.path)) |have| {
        if (std.mem.eql(u8, &have, &try hexOf(e))) {
            present += 1;
        } else if (!replaceable(e.path)) {
            try c.w.print("publish: {s} differs from the published file\n", .{e.path});
            return error.PublishedFileChanged;
        }
    };
    for (entries) |e| {
        const want = try hexOf(e);
        if (try digestOf(c, dst, e.path)) |have| if (std.mem.eql(u8, &have, &want)) continue;
        if (!std.mem.eql(u8, &((try digestOf(c, src, e.path)) orelse return error.Missing), &want))
            return error.StagedFileChanged;
        if (std.fs.path.dirname(e.path)) |d| try dst.createDirPath(c.io, d);
        const part = try std.fmt.allocPrint(
            c.arena,
            "{s}.{d}.part",
            .{ e.path, std.os.linux.getpid() },
        );
        try Io.Dir.copyFile(src, e.path, dst, part, c.io, .{});
        if (!std.mem.eql(u8, &((try digestOf(c, dst, part)) orelse return error.Missing), &want)) {
            try dst.deleteFile(c.io, part);
            return error.CopyChanged;
        }
        try Io.Dir.rename(dst, part, dst, e.path, c.io);
    }
    try c.w.print(
        "publish: {d} files below {s}, {d} already there\n",
        .{ entries.len, to, present },
    );
}

/// `release publish --from DIR --to DIR`.
pub fn command(c: Ctx, argv: []const []const u8) !void {
    const raw = try args.pairs(enum { from, to }, argv);
    try publishRelease(
        c,
        try args.path(try args.need(raw.get(.from))),
        try args.path(try args.need(raw.get(.to))),
    );
}

test {
    _ = @import("publish_test.zig");
}
