// SPDX-License-Identifier: BSD-2-Clause
//! `release check` and `release stage` (08-pipeline RL-04 to RL-06): the tree is the
//! version's tag and clean; then `zig-out/release/`: the repository's document root, the
//! images with `SHA256SUMS`, its detached signature and the key's public half, and
//! `MANIFEST`, every file of the document root with its SHA-256.
//!
//! Invariants: git and gpg by argument vector (ZT-03); gpg reads the GnuPG home it is given
//! and nothing of it reaches the output but the exported public key (PB-04); the output
//! directory is replaced, never merged into (SC-11).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const sha256 = @import("sha256.zig");
const point_run = @import("point_run.zig");

const Ctx = point_run.Ctx;

pub const public_name = "zethro-archive-keyring.pgp";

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

/// RL-06: the fingerprint of the one secret key of `gpg --with-colons --list-secret-keys`.
pub fn fingerprint(colons: []const u8) ![]const u8 {
    var found: ?[]const u8 = null;
    var after_sec = false;
    var it = std.mem.splitScalar(u8, colons, '\n');
    while (it.next()) |line| {
        if (std.mem.startsWith(u8, line, "sec:")) {
            if (found != null) return error.SeveralKeys;
            after_sec = true;
        } else if (after_sec and std.mem.startsWith(u8, line, "fpr:")) {
            var f = std.mem.splitScalar(u8, line, ':');
            for (0..9) |_| _ = f.next();
            const fpr = f.next() orelse return error.NoKey;
            if (fpr.len != 40) return error.NoKey;
            for (fpr) |c| if (!std.ascii.isDigit(c) and (c < 'A' or c > 'F')) return error.NoKey;
            found = fpr;
            after_sec = false;
        }
    }
    return found orelse error.NoKey;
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
    key_dir: []const u8,
    repo: []const u8,
    isos: [2][]const u8,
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
    var files: [2]Sum = undefined;
    for (o.isos, &files) |iso, *f| {
        const name = std.fs.path.basename(iso);
        try Io.Dir.copyFile(cwd, iso, img, name, c.io, .{});
        f.* = .{ .name = name, .sha256 = try sha256.file(c.gpa, c.io, img, name) };
    }
    try write(c, img, "SHA256SUMS", &files);
    // RL-06: the detached signature and the public half, from the GnuPG home alone.
    const sums_path = try std.fs.path.join(c.arena, &.{ o.out, "repo", images, "SHA256SUMS" });
    const sig = try std.fmt.allocPrint(c.arena, "{s}.sig", .{sums_path});
    const gpg = [_][]const u8{ "gpg", "--homedir", o.key_dir, "--batch", "--no-tty" };
    _ = try c.run(&(gpg ++ [_][]const u8{ "--yes", "--output", sig, "--detach-sign", sums_path }));
    const public = try c.run(&(gpg ++ [_][]const u8{"--export"}));
    if (public.len == 0) return error.NoKey;
    try img.writeFile(c.io, .{ .sub_path = public_name, .data = public });
    const fpr = try fingerprint(
        try c.run(&(gpg ++ [_][]const u8{ "--with-colons", "--list-secret-keys" })),
    );
    _ = c.run(&.{ "gpgconf", "--homedir", o.key_dir, "--kill", "gpg-agent" }) catch {};
    try write(c, out, "MANIFEST", try digests(c, root));
    var lbuf: [128]u8 = undefined;
    try c.w.writeAll(try doneLine(&lbuf, o.version, fpr));
}

/// `release stage --version X.Y.Z --key-dir DIR --repo DIR --server ISO --desktop ISO --out DIR`.
pub fn command(c: Ctx, argv: []const []const u8) !void {
    const raw = try args.pairs(enum { version, @"key-dir", repo, server, desktop, out }, argv);
    const version = try args.need(raw.get(.version));
    if (!validVersion(version)) return error.BadVersion;
    try stageRelease(c, .{
        .version = version,
        .key_dir = try args.path(try args.need(raw.get(.@"key-dir"))),
        .repo = try args.path(try args.need(raw.get(.repo))),
        .isos = .{
            try args.path(try args.need(raw.get(.desktop))),
            try args.path(try args.need(raw.get(.server))),
        },
        .out = try args.path(try args.need(raw.get(.out))),
    });
}

test {
    _ = @import("stage_test.zig");
}
