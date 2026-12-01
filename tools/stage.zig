// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `release check` and `release stage` (08-pipeline RL-04 to RL-06): the tree is the
//! version's tag and clean; then `zig-out/release/`: the repository's document root, the
//! images with `SHA256SUMS` and the key's public half, unsigned; `manifest` writes
//! `MANIFEST`, every file of the document root with its SHA-256, once `release adopt` has
//! taken in the signatures (RL-12).
//!
//! Invariants: git by argument vector (ZT-03); no secret key is read (PB-04, RL-06); the
//! output directory is replaced, never merged into (SC-11).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const sha256 = @import("sha256.zig");
const point_run = @import("point_run.zig");

pub const Ctx = point_run.Ctx;

pub const public_name = "zethro-archive-keyring.pgp";

/// D10.14: the static `zethro-verify` for amd64, published beside the images under a name
/// that carries the release's full version.
pub fn verifierName(buf: []u8, version: []const u8) ![]const u8 {
    return std.fmt.bufPrint(buf, "zethro-verify-{s}-amd64", .{version});
}

pub const Sum = struct { name: []const u8, sha256: [32]u8 };

/// Three numbers, each one to three digits.
pub fn validVersion(v: []const u8) bool {
    var parts = std.mem.splitScalar(u8, v, '.');
    var n: usize = 0;
    while (parts.next()) |p| {
        n += 1;
        if (p.len == 0 or p.len > 3) return false;
        for (p) |c| if (!std.ascii.isDigit(c)) return false;
    }
    return n == 3;
}

/// RL-04: `git describe --exact-match --tags HEAD` printed `v<version>`.
pub fn tagIs(describe: []const u8, version: []const u8) bool {
    const t = std.mem.trimEnd(u8, describe, "\n");
    return t.len == version.len + 1 and t[0] == 'v' and std.mem.eql(u8, t[1..], version);
}

fn byName(_: void, a: Sum, b: Sum) bool {
    return std.mem.order(u8, a.name, b.name) == .lt;
}

/// `<hex>  <name>` lines, sorted by name: `SHA256SUMS` and `MANIFEST` alike.
pub fn sums(w: *Io.Writer, files: []Sum) Io.Writer.Error!void {
    std.mem.sort(Sum, files, {}, byName);
    for (files) |f| try w.print("{x}  {s}\n", .{ &f.sha256, f.name });
}

pub fn imagesDir(buf: []u8, version: []const u8) ![]const u8 {
    return std.fmt.bufPrint(buf, "images/{s}", .{version});
}

pub fn doneLine(buf: []u8, version: []const u8, fpr: []const u8) ![]const u8 {
    return std.fmt.bufPrint(buf, "release: {s} staged, signed by {s}\n", .{ version, fpr });
}

/// `release check --root DIR --version X.Y.Z` (RL-04).
pub fn check(c: Ctx, argv: []const []const u8) !void {
    const raw = try args.pairs(enum { root, version }, argv);
    const root = try args.path(try args.need(raw.get(.root)));
    const version = try args.need(raw.get(.version));
    if (!validVersion(version)) return error.BadVersion;
    const describe = c.run(
        &.{ "git", "-C", root, "describe", "--exact-match", "--tags", "HEAD" },
    ) catch {
        try c.w.print("release: HEAD is no tag; the release is the tag v{s}\n", .{version});
        return error.NotTagged;
    };
    if (!tagIs(describe, version)) {
        try c.w.print(
            "release: HEAD is {s}, not v{s}\n",
            .{ std.mem.trimEnd(u8, describe, "\n"), version },
        );
        return error.WrongTag;
    }
    const status = try c.run(&.{ "git", "-C", root, "status", "--porcelain" });
    if (status.len != 0) {
        try c.w.print("release: the tree has changes:\n{s}", .{status});
        return error.TreeChanged;
    }
    try c.w.print("release: v{s} at HEAD, tree clean\n", .{version});
}

fn copyTree(c: Ctx, from: []const u8, to: Io.Dir) !void {
    var src = try Io.Dir.cwd().openDir(c.io, from, .{ .iterate = true });
    defer src.close(c.io);
    var walker = try src.walk(c.arena);
    defer walker.deinit();
    while (try walker.next(c.io)) |e| switch (e.kind) {
        .directory => try to.createDirPath(c.io, e.path),
        .file => try Io.Dir.copyFile(src, e.path, to, e.path, c.io, .{}),
        else => return error.NotAFile,
    };
}

/// Every file below `dir`, its path and SHA-256.
fn digests(c: Ctx, dir: Io.Dir) ![]Sum {
    var out: std.ArrayList(Sum) = .empty;
    var walker = try dir.walk(c.arena);
    defer walker.deinit();
    while (try walker.next(c.io)) |e| {
        if (e.kind != .file) continue;
        const name = try c.arena.dupe(u8, e.path);
        try out.append(
            c.arena,
            .{ .name = name, .sha256 = try sha256.file(c.gpa, c.io, dir, name) },
        );
    }
    return out.items;
}

fn write(c: Ctx, dir: Io.Dir, path: []const u8, files: []Sum) !void {
    var text: Io.Writer.Allocating = .init(c.arena);
    try sums(&text.writer, files);
    try dir.writeFile(c.io, .{ .sub_path = path, .data = text.written() });
}

const Opts = struct {
    version: []const u8,
    /// The binary public half of the release key (PB-04).
    key: []const u8,
    repo: []const u8,
    isos: [2][]const u8,
    /// D10.14: the built `zethro-verify`, listed in `SHA256SUMS` with the images.
    verifier: []const u8,
    out: []const u8,
};

fn stageRelease(c: Ctx, o: Opts) !void {
    const cwd = Io.Dir.cwd();
    try cwd.deleteTree(c.io, o.out);
    try cwd.createDirPath(c.io, try std.fs.path.join(c.arena, &.{ o.out, "repo" }));
    var out = try cwd.openDir(c.io, o.out, .{});
    defer out.close(c.io);
    var root = try out.openDir(c.io, "repo", .{ .iterate = true });
    defer root.close(c.io);
    try copyTree(c, o.repo, root);
    var buf: [64]u8 = undefined;
    const images = try imagesDir(&buf, o.version);
    try root.createDirPath(c.io, images);
    var img = try root.openDir(c.io, images, .{});
    defer img.close(c.io);
    var files: [3]Sum = undefined;
    var vbuf: [64]u8 = undefined;
    const vname = try c.arena.dupe(u8, try verifierName(&vbuf, o.version));
    const from = [_][]const u8{ o.isos[0], o.isos[1], o.verifier };
    for (from, &files, 0..) |src, *f, i| {
        const name = if (i < 2) std.fs.path.basename(src) else vname;
        try Io.Dir.copyFile(cwd, src, img, name, c.io, .{});
        f.* = .{ .name = name, .sha256 = try sha256.file(c.gpa, c.io, img, name) };
    }
    try write(c, img, "SHA256SUMS", &files);
    try Io.Dir.copyFile(cwd, o.key, img, public_name, c.io, .{});
    try c.w.print("release: {s} staged, unsigned\n", .{o.version});
}

/// RL-12, D10.14: the staged `zethro-verify` against its line of the staged `SHA256SUMS`.
pub fn checkStagedVerifier(c: Ctx, out: []const u8, version: []const u8) !void {
    var buf: [64]u8 = undefined;
    const name = try verifierName(&buf, version);
    var dbuf: [64]u8 = undefined;
    const images = try imagesDir(&dbuf, version);
    const rel = try std.fmt.allocPrint(c.arena, "{s}/repo/{s}", .{ out, images });
    var dir = try Io.Dir.cwd().openDir(c.io, rel, .{});
    defer dir.close(c.io);
    const text = try dir.readFileAlloc(c.io, "SHA256SUMS", c.arena, .limited(1 << 16));
    var lines = std.mem.splitScalar(u8, text, '\n');
    const want: ?[32]u8 = while (lines.next()) |l| {
        if (l.len != 66 + name.len or !std.mem.eql(u8, l[64..66], "  ") or
            !std.mem.eql(u8, l[66..], name)) continue;
        var d: [32]u8 = undefined;
        _ = std.fmt.hexToBytes(&d, l[0..64]) catch return error.BadSums;
        break d;
    } else null;
    const sum = want orelse {
        try c.w.print("release-adopt: {s} is not in SHA256SUMS\n", .{name});
        return error.VerifierChecksum;
    };
    if (!try sha256.matches(c.gpa, c.io, dir, name, sum)) {
        try c.w.print("release-adopt: {s} does not match SHA256SUMS\n", .{name});
        return error.VerifierChecksum;
    }
}

/// RL-05, RL-12: `MANIFEST` of the staged release `out`.
pub fn manifest(c: Ctx, out: []const u8) !void {
    var dir = try Io.Dir.cwd().openDir(c.io, out, .{});
    defer dir.close(c.io);
    var root = try dir.openDir(c.io, "repo", .{ .iterate = true });
    defer root.close(c.io);
    try write(c, dir, "MANIFEST", try digests(c, root));
}

/// `release stage --version X.Y.Z --key FILE --repo DIR --server ISO --desktop ISO
/// --verifier EXE --out DIR`.
pub fn command(c: Ctx, argv: []const []const u8) !void {
    const raw = try args.pairs(enum { version, key, repo, server, desktop, verifier, out }, argv);
    const version = try args.need(raw.get(.version));
    if (!validVersion(version)) return error.BadVersion;
    try stageRelease(c, .{
        .version = version,
        .key = try args.path(try args.need(raw.get(.key))),
        .repo = try args.path(try args.need(raw.get(.repo))),
        .isos = .{
            try args.path(try args.need(raw.get(.desktop))),
            try args.path(try args.need(raw.get(.server))),
        },
        .verifier = try args.path(try args.need(raw.get(.verifier))),
        .out = try args.path(try args.need(raw.get(.out))),
    });
}

test {
    _ = @import("stage_test.zig");
}
