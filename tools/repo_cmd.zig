// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The commands of `repo` (08-pipeline PB-04, RP-05, RP-06), on the functions of `repo.zig`.
//!
//! Invariants: the output directory is replaced, never merged into (SC-11); gpg-agent is
//! stopped after each use, so no daemon outlives the command; a tool's error output is
//! escaped before it is shown (SC-04).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const pkglist = @import("pkglist.zig");
const repo = @import("repo.zig");
const epoch = @import("epoch.zig");
const sign = @import("sign.zig");

const max_output = 1 << 20;
const max_deb = 256 * 1024 * 1024;

const Opt = enum {
    dir,
    @"key-dir",
    out,
    @"pkg-dir",
    @"extra-dir",
    keyring,
    version,
    epoch,
    repo,
    work,
    user,
    key,
    fingerprint,
};

const usage =
    \\usage: repo key --dir DIR
    \\       repo import --key FILE --fingerprint FPR --work DIR --out FILE
    \\       repo build [--key-dir DIR] --pkg-dir DIR --keyring DEB --version V --out DIR
    \\                  [--epoch SECONDS] [--extra-dir DIR]
    \\       repo verify --repo DIR --keyring FILE --work DIR --user NAME
    \\
;

const Ctx = struct {
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    env: *const std.process.Environ.Map,

    /// Runs `argv`; its standard output, or `error.ToolFailed` with its errors shown.
    fn run(c: Ctx, argv: []const []const u8) ![]const u8 {
        const res = try c.runAny(argv);
        if (!res.ok) {
            const err = std.ascii.hexEscape(res.err, .upper);
            try c.w.print("repo: {s} failed:\n{f}\n", .{ argv[0], err });
            return error.ToolFailed;
        }
        return res.out;
    }

    const Result = struct { ok: bool, out: []const u8, err: []const u8 };

    fn runAny(c: Ctx, argv: []const []const u8) !Result {
        const res = try std.process.run(c.gpa, c.io, .{
            .argv = argv,
            .stdout_limit = .limited(max_output),
            .stderr_limit = .limited(max_output),
        });
        defer c.gpa.free(res.stdout);
        defer c.gpa.free(res.stderr);
        return .{
            .ok = res.term.success(),
            .out = try c.arena.dupe(u8, res.stdout),
            .err = try c.arena.dupe(u8, res.stderr),
        };
    }

    /// Stops the gpg-agent of `dir`, which gpg started.
    fn stopAgent(c: Ctx, dir: []const u8) !void {
        _ = try c.runAny(&.{ "gpgconf", "--homedir", dir, "--kill", "gpg-agent" });
    }
};

/// A fresh GnuPG home `dir`, mode 0700, with a new test key; its public half beside it.
fn key(c: Ctx, dir: []const u8) !void {
    try repo.keyDir(dir);
    const cwd = Io.Dir.cwd();
    try cwd.deleteTree(c.io, dir);
    try cwd.createDirPath(c.io, dir);
    var d = try cwd.openDir(c.io, dir, .{ .iterate = true });
    defer d.close(c.io);
    try d.setPermissions(c.io, .fromMode(0o700));
    _ = try c.run(&repo.genKeyArgv(dir));
    try pubkey(c, dir, try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ dir, repo.public_name }));
}

/// The public half of the key in `dir`, binary OpenPGP, at `out`.
fn pubkey(c: Ctx, dir: []const u8, out: []const u8) !void {
    try repo.keyDir(dir);
    const data = try c.run(&.{ "gpg", "--homedir", dir, "--batch", "--export" });
    try c.stopAgent(dir);
    if (data.len == 0) return error.NoKey;
    if (std.fs.path.dirname(out)) |p| try Io.Dir.cwd().createDirPath(c.io, p);
    try Io.Dir.cwd().writeFile(c.io, .{ .sub_path = out, .data = data });
}

/// PB-04: the public half in `key`, armored or binary, checked to be the one public key
/// `fingerprint` and written binary to `out`; gpg works in `work`, never in a user's home,
/// and keeps no keyring there, so no gpg-agent is needed, whose socket path a deep `work`
/// would exceed (E, D10.3).
fn import(
    c: Ctx,
    key_file: []const u8,
    fingerprint: []const u8,
    work: []const u8,
    out: []const u8,
) !void {
    if (!sign.validFingerprint(fingerprint) or !sign.handoverOk(work)) return error.BadValue;
    const cwd = Io.Dir.cwd();
    try cwd.deleteTree(c.io, work);
    try cwd.createDirPath(c.io, work);
    try cwd.setFilePermissions(c.io, work, .fromMode(0o700), .{});
    const gpg = [_][]const u8{ "gpg", "--homedir", work, "--batch", "--no-autostart" };
    const colons = try c.run(&(gpg ++ [_][]const u8{ "--with-colons", "--show-keys", key_file }));
    const found = sign.publicFingerprint(colons) catch |err| {
        try c.w.print("repo: {s} must hold one public key and no secret one\n", .{key_file});
        return err;
    };
    if (!std.mem.eql(u8, found, fingerprint)) {
        const what = .{ key_file, found, fingerprint };
        try c.w.print("repo: {s} is the key {s}, not the pin {s}\n", what);
        return error.WrongKey;
    }
    const raw = try cwd.readFileAlloc(c.io, key_file, c.arena, .limited(max_output));
    const data = if (sign.armored(raw))
        try c.run(&(gpg ++ [_][]const u8{ "--output", "-", "--dearmor", key_file }))
    else
        raw;
    if (data.len == 0) return error.NoKey;
    if (std.fs.path.dirname(out)) |p| try cwd.createDirPath(c.io, p);
    try cwd.writeFile(c.io, .{ .sub_path = out, .data = data });
}

const Build = struct {
    /// RP-05: the key that signs `InRelease`; the release repository has none (RL-11).
    key_dir: ?[]const u8,
    pkg_dir: []const u8,
    keyring: []const u8,
    /// RP-07, RP-03: every package below this directory too, one not yet listed: the test
    /// version, or the pool of the releases published before.
    extra_dir: ?[]const u8 = null,
    version: []const u8,
    epoch: i64,
    out: []const u8,
};

/// The debs of `version` in `pkg_dir`, but its keyring, and the keyring `b.keyring`, sorted.
fn debs(c: Ctx, b: Build) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    var dir = try Io.Dir.cwd().openDir(c.io, b.pkg_dir, .{ .iterate = true });
    defer dir.close(c.io);
    var it = dir.iterate();
    const mid = try std.fmt.allocPrint(c.arena, "_{s}_", .{b.version});
    while (try it.next(c.io)) |e| {
        if (e.kind != .file or !std.mem.endsWith(u8, e.name, ".deb")) continue;
        if (std.mem.indexOf(u8, e.name, mid) == null) continue;
        if (std.mem.startsWith(u8, e.name, "zethro-keyring_")) continue;
        const path = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ b.pkg_dir, e.name });
        try list.append(c.arena, path);
    }
    try list.append(c.arena, b.keyring);
    if (b.extra_dir) |x| extra: {
        var dir_x = Io.Dir.cwd().openDir(c.io, x, .{ .iterate = true }) catch |err| switch (err) {
            error.FileNotFound => break :extra, // RP-03: before the first release is published
            else => return err,
        };
        defer dir_x.close(c.io);
        var all = try dir_x.walk(c.arena);
        while (try all.next(c.io)) |e| {
            if (e.kind != .file or !std.mem.endsWith(u8, e.basename, ".deb")) continue;
            for (list.items) |have| {
                if (std.mem.eql(u8, std.fs.path.basename(have), e.basename)) break;
            } else {
                const path = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ x, e.path });
                try list.append(c.arena, path);
            }
        }
    }
    std.mem.sort([]const u8, list.items, {}, struct {
        fn lt(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.lessThan(u8, std.fs.path.basename(x), std.fs.path.basename(y));
        }
    }.lt);
    return list.items;
}

/// RP-05: the pool, `Packages`, `Release`, `InRelease` under `b.out`, replaced whole.
fn build(c: Ctx, b: Build) !void {
    if (b.key_dir) |k| try repo.keyDir(k);
    const cwd = Io.Dir.cwd();
    try cwd.deleteTree(c.io, b.out);
    var out = try cwd.createDirPathOpen(c.io, b.out, .{});
    defer out.close(c.io);
    var packages: Io.Writer.Allocating = .init(c.arena);
    for (try debs(c, b)) |path| {
        const name = std.fs.path.basename(path);
        const to = try repo.poolPath(c.arena, name);
        try out.createDirPath(c.io, std.fs.path.dirname(to).?);
        const data = try cwd.readFileAlloc(c.io, path, c.arena, .limited(max_deb));
        try out.writeFile(c.io, .{ .sub_path = to, .data = data });
        var sha: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(data, &sha, .{});
        const control = try c.run(&.{ "dpkg-deb", "--field", path });
        try repo.stanza(&packages.writer, control, to, data.len, sha);
    }
    const index = "main/binary-amd64/Packages";
    try out.createDirPath(c.io, "dists/zethro/main/binary-amd64");
    try out.writeFile(c.io, .{ .sub_path = "dists/zethro/" ++ index, .data = packages.written() });
    var sha: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(packages.written(), &sha, .{});
    var rel: Io.Writer.Allocating = .init(c.arena);
    const entry: repo.Index = .{ .path = index, .size = packages.written().len, .sha256 = sha };
    try repo.release(&rel.writer, b.version, b.epoch, &.{entry});
    try out.writeFile(c.io, .{ .sub_path = "dists/zethro/Release", .data = rel.written() });
    const k = b.key_dir orelse return;
    const release_path = try std.fmt.allocPrint(c.arena, "{s}/dists/zethro/Release", .{b.out});
    const signed = try std.fmt.allocPrint(c.arena, "{s}/dists/zethro/InRelease", .{b.out});
    _ = try c.run(&repo.signArgv(k, release_path, signed));
    try c.stopAgent(k);
}

/// RP-06: apt-get accepts `repo_dir` with `keyring`, and refuses it with a key made here.
fn verify(
    c: Ctx,
    repo_dir: []const u8,
    keyring: []const u8,
    work: []const u8,
    user: []const u8,
) !void {
    try repo.keyDir(work);
    // A `file:` source takes an absolute path.
    if (repo_dir[0] != '/') return error.BadValue;
    const cwd = Io.Dir.cwd();
    try cwd.deleteTree(c.io, work);
    const other_home = try std.fmt.allocPrint(c.arena, "{s}/k", .{work});
    try key(c, other_home);
    const other_key = try std.fmt.allocPrint(c.arena, "{s}/" ++ repo.public_name, .{other_home});
    const cases = [_]struct { []const u8, []const u8, bool }{
        .{ "good", keyring, true },
        .{ "other", other_key, false },
    };
    for (cases) |case| {
        const dir = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ work, case[0] });
        for ([_][]const u8{
            "etc/apt/apt.conf.d",  "etc/apt/preferences.d",  "etc/apt/trusted.gpg.d",
            "state/lists/partial", "cache/archives/partial", "log",
        }) |sub| {
            try cwd.createDirPath(c.io, try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ dir, sub }));
        }
        const k = try std.fmt.allocPrint(c.arena, "{s}/key.pgp", .{dir});
        try Io.Dir.copyFile(cwd, case[1], cwd, k, c.io, .{});
        var src: Io.Writer.Allocating = .init(c.arena);
        try repo.checkSource(&src.writer, repo_dir, k);
        const sources = try std.fmt.allocPrint(c.arena, "{s}/zethro.sources", .{dir});
        try cwd.writeFile(c.io, .{ .sub_path = sources, .data = src.written() });
        const status = try std.fmt.allocPrint(c.arena, "{s}/status", .{dir});
        try cwd.writeFile(c.io, .{ .sub_path = status, .data = "" });
        const res = try c.runAny(try repo.aptArgv(c.arena, dir, user));
        const all = try std.mem.concat(c.arena, u8, &.{ res.out, res.err });
        const refused = std.mem.indexOf(u8, all, "is not signed") != null;
        const clean = res.ok and std.mem.indexOf(u8, all, "W:") == null and
            std.mem.indexOf(u8, all, "E:") == null;
        if (case[2] and (refused or !clean)) {
            const shown = std.ascii.hexEscape(all, .upper);
            try c.w.print("repo: apt-get refused the repository with its key:\n{f}\n", .{shown});
            return error.NotAccepted;
        }
        if (!case[2] and !refused) {
            const shown = std.ascii.hexEscape(all, .upper);
            try c.w.print("repo: apt-get took the repository with another key:\n{f}\n", .{shown});
            return error.NotRefused;
        }
    }
}

/// PB-01: `--epoch`, else the commit date or SOURCE_DATE_EPOCH, else the current time.
fn buildDate(c: Ctx, given: ?[]const u8) !i64 {
    const max = std.math.maxInt(u32);
    if (given) |g| return args.int(i64, g, 0, max);
    if (try epoch.resolve(c.gpa, c.arena, c.io, ".", c.env)) |d| return args.int(i64, d, 0, max);
    return @intCast(@divFloor(Io.Clock.real.now(c.io).nanoseconds, std.time.ns_per_s));
}

fn need(raw: anytype, o: Opt) ![]const u8 {
    return args.path(try args.need(raw.get(o)));
}

fn command(c: Ctx, argv: []const []const u8) !void {
    if (argv.len < 1) return error.MissingOption;
    const raw = try args.pairs(Opt, argv[1..]);
    const cmd = argv[0];
    if (std.mem.eql(u8, cmd, "key")) {
        try key(c, try need(raw, .dir));
        try c.w.print("repo: key {s}\n", .{raw.get(.dir).?});
    } else if (std.mem.eql(u8, cmd, "import")) {
        const fpr = try args.need(raw.get(.fingerprint));
        try import(c, try need(raw, .key), fpr, try need(raw, .work), try need(raw, .out));
        try c.w.print("repo: release key {s} {s}\n", .{ fpr, raw.get(.out).? });
    } else if (std.mem.eql(u8, cmd, "build")) {
        const version = try args.need(raw.get(.version));
        if (!pkglist.validVersion(version)) return error.BadValue;
        try build(c, .{
            .key_dir = if (raw.get(.@"key-dir")) |k| try args.path(k) else null,
            .pkg_dir = try need(raw, .@"pkg-dir"),
            .keyring = try need(raw, .keyring),
            .extra_dir = if (raw.get(.@"extra-dir")) |x| try args.path(x) else null,
            .version = version,
            .epoch = try buildDate(c, raw.get(.epoch)),
            .out = try need(raw, .out),
        });
        try c.w.print("repo: {s}\n", .{raw.get(.out).?});
    } else if (std.mem.eql(u8, cmd, "verify")) {
        const user = try args.user(try args.need(raw.get(.user)));
        try verify(c, try need(raw, .repo), try need(raw, .keyring), try need(raw, .work), user);
        try c.w.writeAll("repo: verified: accepted with its key, refused with another\n");
    } else return error.UnknownCommand;
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [4096]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    const c: Ctx = .{
        .gpa = init.gpa,
        .arena = arena,
        .io = init.io,
        .w = w,
        .env = init.environ_map,
    };
    command(c, argv[1..]) catch |err| {
        try w.print("repo: failed: {t}\n{s}", .{ err, usage });
        try w.flush();
        return 1;
    };
    try w.flush();
    return 0;
}

test "debs: the release's packages, then the earlier ones of a published pool, each once" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const old = "pool/main/z/zethro-setup/zethro-setup_1.0.1_amd64.deb";
    const again = "pool/main/z/zethro-setup/zethro-setup_1.0.2_amd64.deb";
    const ring = "pkg/zethro-keyring_1.0.2_all.deb";
    for ([_][]const u8{ "pkg/zethro-setup_1.0.2_amd64.deb", ring, old, again }) |f| {
        try tmp.dir.createDirPath(t.io, std.fs.path.dirname(f).?);
        try tmp.dir.writeFile(t.io, .{ .sub_path = f, .data = "" });
    }
    const root = try tmp.dir.realPathFileAlloc(t.io, ".", a);
    var discard: Io.Writer.Discarding = .init(&.{});
    var env: std.process.Environ.Map = .init(a);
    const w = &discard.writer;
    const c: Ctx = .{ .gpa = t.allocator, .arena = a, .io = t.io, .w = w, .env = &env };
    var b: Build = .{
        .key_dir = null,
        .pkg_dir = try std.fmt.allocPrint(a, "{s}/pkg", .{root}),
        .keyring = try std.fmt.allocPrint(a, "{s}/" ++ ring, .{root}),
        .extra_dir = try std.fmt.allocPrint(a, "{s}/pool", .{root}),
        .version = "1.0.2",
        .epoch = 0,
        .out = "",
    };
    const got = try debs(c, b);
    try t.expectEqual(@as(usize, 3), got.len);
    try t.expect(std.mem.endsWith(u8, got[1], "/" ++ old));
    try t.expect(std.mem.endsWith(u8, got[2], "/pkg/zethro-setup_1.0.2_amd64.deb"));
    // The first release: no published pool yet.
    b.extra_dir = try std.fmt.allocPrint(a, "{s}/none", .{root});
    try t.expectEqual(@as(usize, 2), (try debs(c, b)).len);
}
