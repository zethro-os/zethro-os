// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The indexes of the image's package repository with its pool (03-installer IN-07): for
//! each component the pool uses, the base image's `Packages` with the pool's stanzas after
//! them, as `Packages` and `Packages.gz`, a component Release where the base has none, and
//! `dists/trixie/Release` with every component and the new digests (`image_repo.zig`).
//!
//! Invariants: the base's index files are read from the verified base image only; each
//! stanza is made from the cached file the lock matched (SC-03); xorriso, gzip and dpkg-deb
//! run by argument vector (ZT-03); writes stay under the stage tree (SC-11).

const std = @import("std");
const Io = std.Io;
const poollock = @import("poollock.zig");
const repo = @import("image_repo.zig");

const max_index = 64 << 20;

const Ctx = struct {
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    base_iso: []const u8,
    /// `<stage>/from-base`, where the base's files are extracted; not in the image.
    from: []const u8,
    /// `<stage>/dists`, mapped over `/dists/trixie`.
    dists: []const u8,
    cache_pool: []const u8,

    fn fmt(c: Ctx, comptime f: []const u8, a: anytype) ![]const u8 {
        return std.fmt.allocPrint(c.arena, f, a);
    }

    fn run(c: Ctx, argv: []const []const u8) !?[]const u8 {
        const res = try std.process.run(c.gpa, c.io, .{
            .argv = argv,
            .stdout_limit = .limited(max_index),
            .stderr_limit = .limited(1 << 16),
        });
        defer c.gpa.free(res.stdout);
        defer c.gpa.free(res.stderr);
        if (!res.term.success()) return null;
        return try c.arena.dupe(u8, res.stdout);
    }

    fn must(c: Ctx, argv: []const []const u8) ![]const u8 {
        return try c.run(argv) orelse {
            try c.w.print("image: index: {s} failed\n", .{argv[0]});
            return error.ToolFailed;
        };
    }

    /// The base image's file `/dists/trixie/<sub>`, or null when the image has none.
    fn extract(c: Ctx, sub: []const u8) !?[]const u8 {
        const cwd = Io.Dir.cwd();
        const flat = try std.mem.replaceOwned(u8, c.arena, sub, "/", "-");
        const to = try c.fmt("{s}/{s}", .{ c.from, flat });
        cwd.deleteFile(c.io, to) catch |err| if (err != error.FileNotFound) return err;
        const in_iso = try c.fmt("/dists/trixie/{s}", .{sub});
        const argv = [_][]const u8{
            "xorriso", "-osirrox", "on", "-indev", c.base_iso, "-extract", in_iso, to,
        };
        _ = try c.run(&argv) orelse return null;
        return cwd.readFileAlloc(c.io, to, c.arena, .limited(max_index)) catch |err| switch (err) {
            error.FileNotFound => null,
            else => err,
        };
    }

    /// The stanzas of the pool files of `comp`.
    fn stanzas(c: Ctx, locked: []const poollock.Entry, comp: []const u8) ![]const u8 {
        var out: Io.Writer.Allocating = .init(c.arena);
        for (locked) |e| {
            const of = repo.componentOf(e.filename) orelse return error.BadFilename;
            if (!std.mem.eql(u8, of, comp)) continue;
            const deb = try c.fmt("{s}/{s}", .{ c.cache_pool, e.basename() });
            const data = try Io.Dir.cwd().readFileAlloc(c.io, deb, c.arena, .limited(1 << 30));
            var md5: [16]u8 = undefined;
            std.crypto.hash.Md5.hash(data, &md5, .{});
            const control = try c.must(&.{ "dpkg-deb", "--field", deb });
            try repo.stanza(&out.writer, control, e.filename, data.len, md5, e.sha256);
        }
        return out.written();
    }

    /// `<comp>/binary-amd64`: the base's stanzas and `added`, its component Release if new;
    /// the indexes written are appended to `indexes`.
    fn component(
        c: Ctx,
        comp: []const u8,
        added: []const u8,
        main_release: []const u8,
        indexes: *std.ArrayList(repo.Index),
    ) !void {
        const cwd = Io.Dir.cwd();
        const rel = try c.fmt("{s}/binary-amd64", .{comp});
        var base_text: []const u8 = "";
        if (try c.extract(try c.fmt("{s}/Packages.gz", .{rel})) != null) {
            const gz = try c.fmt("{s}/{s}-binary-amd64-Packages.gz", .{ c.from, comp });
            base_text = try c.must(&.{ "gzip", "-dc", gz });
        }
        const ends = base_text.len == 0 or std.mem.endsWith(u8, base_text, "\n\n");
        const sep: []const u8 = if (ends) "" else "\n";
        const text = try std.mem.concat(c.arena, u8, &.{ base_text, sep, added });
        const dir = try c.fmt("{s}/{s}", .{ c.dists, rel });
        try cwd.createDirPath(c.io, dir);
        const packages = try c.fmt("{s}/Packages", .{dir});
        try cwd.writeFile(c.io, .{ .sub_path = packages, .data = text });
        // gzip -n: no name or time in the header, so the file follows its content (PB-01).
        _ = try c.must(&.{ "gzip", "-n", "-9", "-k", "-f", packages });
        const gz = try c.fmt("{s}.gz", .{packages});
        const packed_gz = try cwd.readFileAlloc(c.io, gz, c.arena, .limited(max_index));
        try indexes.append(c.arena, .{ .path = try c.fmt("{s}/Packages", .{rel}), .data = text });
        const gz_path = try c.fmt("{s}/Packages.gz", .{rel});
        try indexes.append(c.arena, .{ .path = gz_path, .data = packed_gz });
        if (try c.extract(try c.fmt("{s}/Release", .{rel})) != null) return;
        var r: Io.Writer.Allocating = .init(c.arena);
        try repo.componentRelease(&r.writer, main_release, comp);
        const own = try c.fmt("{s}/Release", .{dir});
        try cwd.writeFile(c.io, .{ .sub_path = own, .data = r.written() });
        const own_path = try c.fmt("{s}/Release", .{rel});
        try indexes.append(c.arena, .{ .path = own_path, .data = r.written() });
    }
};

/// Writes `<stage>/dists`, which the image maps over `/dists/trixie`.
pub fn write(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    base_iso: []const u8,
    stage: []const u8,
    cache_pool: []const u8,
    locked: []const poollock.Entry,
) !void {
    const c: Ctx = .{
        .gpa = gpa,
        .arena = arena,
        .io = io,
        .w = w,
        .base_iso = base_iso,
        .from = try std.fmt.allocPrint(arena, "{s}/from-base", .{stage}),
        .dists = try std.fmt.allocPrint(arena, "{s}/dists", .{stage}),
        .cache_pool = cache_pool,
    };
    try Io.Dir.cwd().createDirPath(io, c.from);
    try Io.Dir.cwd().createDirPath(io, c.dists);
    const base_release = try c.extract("Release") orelse return error.NoBaseRelease;
    const main_release = try c.extract("main/binary-amd64/Release") orelse
        return error.NoBaseRelease;
    var used: std.ArrayList([]const u8) = .empty;
    var indexes: std.ArrayList(repo.Index) = .empty;
    for (repo.components) |comp| {
        const added = try c.stanzas(locked, comp);
        if (added.len == 0) continue;
        try used.append(arena, comp);
        try c.component(comp, added, main_release, &indexes);
    }
    var out: Io.Writer.Allocating = .init(arena);
    try repo.release(&out.writer, base_release, used.items, indexes.items);
    const release = try c.fmt("{s}/Release", .{c.dists});
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = release, .data = out.written() });
    const n = .{ used.items.len, locked.len };
    try w.print("image: index: {d} components, {d} pool stanzas\n", n);
}
