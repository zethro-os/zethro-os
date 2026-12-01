// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `previous` (09-testing MX-12): the previous release's test images and packages, built from
//! its tag. The tag's tree is exported with `git archive` into `<cache>/previous/src` and built
//! there with its own `zig build image -Dtest=true`, its date the tag's commit date, into
//! `<cache>/previous`, which shares the cache's `fetch` and `archive`; its packages, with its
//! test keyring, are gathered into `<cache>/previous/debs` for the previous repository.
//!
//! Invariants: git, tar, the zig of the build and `repo` run by argument vector (ZT-03); the
//! tag passes `validTag` (SC-01); writes stay under `<cache>/previous` (SC-11).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");

/// `v` and three numbers.
pub fn validTag(tag: []const u8) bool {
    if (tag.len < 6 or tag.len > 32 or tag[0] != 'v') return false;
    var parts = std.mem.splitScalar(u8, tag[1..], '.');
    var n: usize = 0;
    while (parts.next()) |p| {
        n += 1;
        if (p.len == 0) return false;
        for (p) |c| if (!std.ascii.isDigit(c)) return false;
    }
    return n == 3;
}

/// MX-13: from 0.8 a tag's test images are one per variant, `-test-<variant>`, and not one `-test`.
pub fn hasVariants(tag: []const u8) bool {
    var parts = std.mem.splitScalar(u8, tag[1..], '.');
    const major = parts.next() orelse return false;
    const minor = parts.next() orelse return false;
    if (!std.mem.eql(u8, major, "0")) return true;
    return (std.fmt.parseInt(u32, minor, 10) catch 0) >= 8;
}

pub fn versionOf(tag: []const u8) []const u8 {
    return tag[1..];
}

/// The release's packages of its `zig-out/pkg` but its keyring, which carries the release key,
/// and the test keyring of its `zig-out/test-pkg`, which its test images trust.
pub fn debs(
    arena: std.mem.Allocator,
    version: []const u8,
    tree: []const u8,
    pkg: []const []const u8,
    test_pkg: []const []const u8,
) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    // The tree at the release's version: the guest holds these, and the repository would hold
    // two files of one name and version (D10.15).
    if (std.mem.eql(u8, version, tree)) return out.items;
    const mid = try std.fmt.allocPrint(arena, "_{s}_", .{version});
    for (pkg) |n| {
        if (!std.mem.endsWith(u8, n, ".deb") or std.mem.indexOf(u8, n, mid) == null) continue;
        if (std.mem.startsWith(u8, n, "zethro-keyring_")) continue;
        try out.append(arena, try std.fmt.allocPrint(arena, "pkg/{s}", .{n}));
    }
    for (test_pkg) |n| {
        if (!std.mem.startsWith(u8, n, "zethro-keyring_") or std.mem.indexOf(u8, n, mid) == null)
            continue;
        try out.append(arena, try std.fmt.allocPrint(arena, "test-pkg/{s}", .{n}));
    }
    return out.items;
}

/// MX-12: the files of `lock`'s entries that `old` lacks, by `Filename`: the Debian packages
/// the lists added since the previous release, which a cell cannot fetch from Debian's mirror.
pub fn newDebs(arena: std.mem.Allocator, lock: []const u8, old: []const u8) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, lock, '\n');
    while (it.next()) |line| {
        const key = "Filename: ";
        if (!std.mem.startsWith(u8, line, key)) continue;
        const path = line[key.len..];
        const file = std.fs.path.basename(path);
        if (!std.mem.startsWith(u8, path, "pool/") or std.mem.indexOf(u8, path, "..") != null or
            !std.mem.endsWith(u8, file, ".deb")) return error.BadLock;
        for (file) |ch| if (!std.ascii.isAlphanumeric(ch) and
            std.mem.indexOfScalar(u8, ".+~_-", ch) == null) return error.BadLock;
        const whole = try std.fmt.allocPrint(arena, "\n{s}\n", .{line});
        if (std.mem.indexOf(u8, old, whole) != null) continue;
        try out.append(arena, file);
    }
    return out.items;
}

/// D10.15: the tree's packages at its test version `<tree>+t1` but its keyring, which carries
/// the current test key; the previous repository's own keyring carries the previous one.
pub fn nextDebs(
    arena: std.mem.Allocator,
    tree: []const u8,
    names: []const []const u8,
) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    const mid = try std.fmt.allocPrint(arena, "_{s}+t1_", .{tree});
    for (names) |n| {
        if (!std.mem.endsWith(u8, n, ".deb") or std.mem.indexOf(u8, n, mid) == null) continue;
        if (std.mem.startsWith(u8, n, "zethro-keyring_")) continue;
        try out.append(arena, n);
    }
    return out.items;
}

/// The tag's own image step: its test images too, into its cache, signed with a key of its own.
pub fn buildArgv(
    arena: std.mem.Allocator,
    zig: []const u8,
    tag: []const u8,
    cache: []const u8,
    key: []const u8,
    release_key: ?[]const u8,
) ![]const []const u8 {
    // From 1.0 the build wants the published public key, the one its pin names (08 RL-04).
    const major = std.mem.indexOfScalar(u8, tag, '.').?;
    if (!std.mem.eql(u8, tag[1..major], "0")) return arena.dupe([]const u8, &.{
        zig,
        "build",
        "image",
        "-Dtest=true",
        try std.fmt.allocPrint(arena, "-Dcache={s}", .{cache}),
        try std.fmt.allocPrint(arena, "-Drelease-key={s}", .{release_key orelse
            return error.NoReleaseKey}),
    });
    return arena.dupe([]const u8, &.{
        zig,
        "build",
        "image",
        "-Dtest=true",
        try std.fmt.allocPrint(arena, "-Dcache={s}", .{cache}),
        try std.fmt.allocPrint(arena, "-Dsigning-key={s}", .{key}),
    });
}

const Ctx = struct {
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,

    fn run(
        c: Ctx,
        argv: []const []const u8,
        cwd: ?[]const u8,
        env: ?*const std.process.Environ.Map,
    ) ![]const u8 {
        const res = try std.process.run(c.gpa, c.io, .{
            .argv = argv,
            .cwd = if (cwd) |p| .{ .path = p } else .inherit,
            .environ_map = env,
            .stdout_limit = .limited(16 << 20),
            .stderr_limit = .limited(16 << 20),
        });
        defer c.gpa.free(res.stdout);
        defer c.gpa.free(res.stderr);
        if (!res.term.success()) {
            const out = std.ascii.hexEscape(res.stdout, .upper);
            const err = std.ascii.hexEscape(res.stderr, .upper);
            try c.w.print("previous: {s} failed:\n{f}\n{f}\n", .{ argv[0], out, err });
            return error.ToolFailed;
        }
        return c.arena.dupe(u8, res.stdout);
    }

    fn path(c: Ctx, a: []const u8, b: []const u8) ![]const u8 {
        return std.fmt.allocPrint(c.arena, "{s}/{s}", .{ a, b });
    }
};

/// The file names of `dir`, or none when it does not exist.
fn listDir(c: Ctx, dir: []const u8) ![]const []const u8 {
    var d = Io.Dir.cwd().openDir(c.io, dir, .{ .iterate = true }) catch return &.{};
    defer d.close(c.io);
    var out: std.ArrayList([]const u8) = .empty;
    var it = d.iterate();
    while (try it.next(c.io)) |e| {
        if (e.kind == .file) try out.append(c.arena, try c.arena.dupe(u8, e.name));
    }
    return out.items;
}

/// D10.15: the tree's packages at its test version, for an update from the tag's release.
fn copyNext(c: Ctx, tree: []const u8, next: []const u8, out: []const u8) !void {
    const cwd = Io.Dir.cwd();
    for (try nextDebs(c.arena, tree, try listDir(c, next))) |file| {
        try Io.Dir.copyFile(cwd, try c.path(next, file), cwd, try c.path(out, file), c.io, .{});
    }
}

const Opt = enum { root, tag, cache, zig, repo, tree, next, @"release-key" };

fn build(c: Ctx, env_in: *const std.process.Environ.Map, argv: []const []const u8) !void {
    const raw = try args.pairs(Opt, argv);
    const root = try args.path(try args.need(raw.get(.root)));
    const tag = try args.need(raw.get(.tag));
    if (!validTag(tag)) return error.BadValue;
    const cache = try args.path(try args.need(raw.get(.cache)));
    const zig = try args.path(try args.need(raw.get(.zig)));
    const repo_tool = try args.path(try args.need(raw.get(.repo)));
    const tree = try args.need(raw.get(.tree));
    const next = try args.path(try args.need(raw.get(.next)));
    const release_key = if (raw.get(.@"release-key")) |k| try args.path(k) else null;
    const cwd = Io.Dir.cwd();
    const prev = try c.path(cache, "previous");
    const src = try c.path(prev, "src");
    try cwd.deleteTree(c.io, src);
    try cwd.createDirPath(c.io, src);
    // The tag's tree, as committed.
    const tar = try c.path(prev, "src.tar");
    _ = try c.run(&.{ "git", "-C", root, "archive", "--format=tar", "-o", tar, tag }, null, null);
    _ = try c.run(&.{ "tar", "-xf", tar, "-C", src }, null, null);
    try cwd.deleteFile(c.io, tar);
    // 08-pipeline PB-01: the tag's commit date, since the export has no history.
    const date = try c.run(&.{ "git", "-C", root, "log", "-1", "--format=%ct", tag }, null, null);
    for ([_][]const u8{ "fetch", "archive" }) |shared| {
        const link = try c.path(prev, shared);
        cwd.deleteFile(c.io, link) catch {};
        try cwd.symLink(c.io, try c.path("..", shared), link, .{});
    }
    const key = try c.path(prev, "release-key");
    if (cwd.access(c.io, key, .{})) |_| {} else |_| {
        _ = try c.run(&.{ repo_tool, "key", "--dir", key }, null, null);
    }
    var env = try env_in.clone(c.arena);
    try env.put("SOURCE_DATE_EPOCH", std.mem.trim(u8, date, " \n"));
    try c.w.print("previous: building {s} in {s}\n", .{ tag, src });
    try c.w.flush();
    _ = try c.run(try buildArgv(c.arena, zig, tag, prev, key, release_key), src, &env);
    // The packages of the previous repository (MX-12).
    const out = try c.path(prev, "debs");
    try cwd.deleteTree(c.io, out);
    try cwd.createDirPath(c.io, out);
    const zig_out = try c.path(src, "zig-out");
    const pkg = try listDir(c, try c.path(zig_out, "pkg"));
    const test_pkg = try listDir(c, try c.path(zig_out, "test-pkg"));
    for (try debs(c.arena, versionOf(tag), tree, pkg, test_pkg)) |rel| {
        const to = try c.path(out, std.fs.path.basename(rel));
        try Io.Dir.copyFile(cwd, try c.path(zig_out, rel), cwd, to, c.io, .{});
    }
    try copyNext(c, tree, next, out);
    // MX-12: the Debian packages this tree's lists added, from the cache's pool.
    const lock_rel = "conf/packages/pool.lock";
    const limit: std.Io.Limit = .limited(1 << 22);
    const lock = try cwd.readFileAlloc(c.io, try c.path(root, lock_rel), c.arena, limit);
    const old = try cwd.readFileAlloc(c.io, try c.path(src, lock_rel), c.arena, limit);
    for (try newDebs(c.arena, lock, old)) |file| {
        const from = try c.path(try c.path(cache, "archive/pool"), file);
        try Io.Dir.copyFile(cwd, from, cwd, try c.path(out, file), c.io, .{});
    }
    try c.w.print("previous: {s}\n", .{prev});
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [4096]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    const c: Ctx = .{ .gpa = init.gpa, .arena = arena, .io = init.io, .w = w };
    build(c, init.environ_map, argv[1..]) catch |err| {
        try w.print("previous: failed: {t}\nusage: previous --root DIR --tag vX.Y.Z --cache DIR " ++
            "--zig ZIG --repo REPO-TOOL --tree VERSION --next DIR [--release-key FILE]\n", .{err});
        try w.flush();
        return 1;
    };
    try w.flush();
    return 0;
}

test {
    _ = @import("previous_test.zig");
}
