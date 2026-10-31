// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `release point` (08-pipeline RL-01 to RL-03), run on the build machine: Debian's current
//! netinst against the pin; on a newer point release the netinst fetched as PB-05 fetches it,
//! the pool resolved again against the signed index, and the three files written; with
//! `--commit yes` committed on `dev/point-<major>.<minor>`.
//!
//! Invariants: curl, gpgv, apt-get, xorriso, gzip and git by argument vector (ZT-03); apt
//! works in a private state directory under `<cache>/point` with an empty dpkg status and
//! the system's `debian-archive-keyring` (SC-07); nothing is written below the root before
//! every step succeeded, and then only the three files of RL-03 (SC-11).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const base = @import("base.zig");
const fetch = @import("fetch_base.zig");
const fetch_run = @import("fetch_base_run.zig");
const pkglist = @import("pkglist.zig");
const point = @import("point.zig");

const current_url = "https://cdimage.debian.org/debian-cd/current/amd64/iso-cd";
const archive_keyring = "/usr/share/keyrings/debian-archive-keyring.gpg";
const max_out = 1 << 24;
const max_index = 1 << 28;

pub const Ctx = struct {
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,

    pub fn run(c: Ctx, argv: []const []const u8) ![]const u8 {
        return c.runIn(null, argv);
    }

    /// `argv` in `cwd`, or here; its output, or `error.CommandFailed` with its error shown.
    pub fn runIn(c: Ctx, cwd: ?[]const u8, argv: []const []const u8) ![]const u8 {
        const res = try std.process.run(c.gpa, c.io, .{
            .argv = argv,
            .cwd = if (cwd) |d| .{ .path = d } else .inherit,
            .stdout_limit = .limited(max_out),
            .stderr_limit = .limited(max_out),
        });
        defer c.gpa.free(res.stdout);
        defer c.gpa.free(res.stderr);
        if (!res.term.success()) {
            try c.w.print("release: {s} failed: {f}\n", .{
                argv[0], std.ascii.hexEscape(res.stderr[0..@min(res.stderr.len, 4096)], .upper),
            });
            return error.CommandFailed;
        }
        return c.arena.dupe(u8, res.stdout);
    }

    pub fn path(c: Ctx, a: []const u8, b: []const u8) ![]const u8 {
        return std.fs.path.join(c.arena, &.{ a, b });
    }

    fn read(c: Ctx, p: []const u8, limit: usize) ![]u8 {
        return Io.Dir.cwd().readFileAlloc(c.io, p, c.arena, .limited(limit));
    }
};

/// PB-05: one download, a line of the fetch log.
fn logged(c: Ctx, cache: []const u8, l: fetch_run.Logged) !void {
    try fetch_run.log(c.gpa, c.arena, c.io, cache, l);
}

/// RL-01: Debian's current netinst, from the signed `SHA256SUMS` of `current`.
fn current(c: Ctx, cache: []const u8, dir: []const u8) !point.Netinst {
    const sums = try c.path(dir, "SHA256SUMS");
    const sign = try c.path(dir, "SHA256SUMS.sign");
    for ([_][]const u8{ sums, sign }) |p| {
        const url = try std.fmt.allocPrint(
            c.arena,
            "{s}/{s}",
            .{ current_url, std.fs.path.basename(p) },
        );
        const via = try c.run(&fetch.curlArgv(url, p));
        const against = "the signature of the CD signing key";
        try logged(c, cache, .{ .url = url, .via = via, .path = p, .against = against });
    }
    const res = try std.process.run(c.gpa, c.io, .{ .argv = &fetch.gpgvArgv(sign, sums) });
    defer c.gpa.free(res.stdout);
    defer c.gpa.free(res.stderr);
    if (!res.term.success() or !fetch.goodSignature(res.stderr)) return error.BadSignature;
    return point.netinst(try c.read(sums, 1 << 16)) orelse error.NoNetinst;
}

/// The apt options of a private state directory `a` (RL-02).
pub fn aptOpts(c: Ctx, a: []const u8, user: []const u8) ![]const []const u8 {
    const pairs = [_][2][]const u8{
        .{ "Dir", "" },                                 .{ "Dir::Etc", "/etc/apt" },
        .{ "Dir::Etc::SourceList", "/debian.sources" }, .{ "Dir::State", "/state" },
        .{ "Dir::State::status", "/status" },           .{ "Dir::Cache", "/cache" },
        .{ "Dir::Log", "/log" },
    };
    var out: std.ArrayList([]const u8) = .empty;
    for (pairs) |p| {
        try out.append(c.arena, "-o");
        try out.append(c.arena, try std.fmt.allocPrint(c.arena, "{s}={s}{s}", .{ p[0], a, p[1] }));
    }
    const fixed = [_][]const u8{
        "Dir::Etc::SourceParts=-",    "Debug::NoLocking=1", "APT::Architecture=amd64",
        "APT::Architectures::=amd64",
    };
    for (fixed) |f| try out.appendSlice(c.arena, &.{ "-o", f });
    try out.appendSlice(
        c.arena,
        &.{ "-o", try std.fmt.allocPrint(c.arena, "APT::Sandbox::User={s}", .{user}) },
    );
    return out.items;
}

/// A fresh private state directory `a` with the one source `source` and an empty status.
pub fn aptDir(c: Ctx, a: []const u8, source: []const u8) !void {
    const cwd = Io.Dir.cwd();
    try cwd.deleteTree(c.io, a);
    const dirs = [_][]const u8{
        "etc/apt/apt.conf.d",  "etc/apt/preferences.d",  "etc/apt/trusted.gpg.d",
        "state/lists/partial", "cache/archives/partial", "log",
    };
    for (dirs) |d| try cwd.createDirPath(c.io, try c.path(a, d));
    try cwd.writeFile(c.io, .{ .sub_path = try c.path(a, "status"), .data = "" });
    try cwd.writeFile(c.io, .{ .sub_path = try c.path(a, "debian.sources"), .data = source });
}

/// The state directory of RL-02: the pin's mirror, suite and components.
fn aptState(c: Ctx, a: []const u8, pin: base.Base) !void {
    var src: Io.Writer.Allocating = .init(c.arena);
    try src.writer.print(
        "Types: deb\nURIs: {s}\nSuites: {s}\nComponents:",
        .{ pin.mirror, pin.suite },
    );
    for (pin.components) |k| try src.writer.print(" {s}", .{k});
    try src.writer.print("\nSigned-By: {s}\n", .{archive_keyring});
    try aptDir(c, a, src.written());
}

const Index = struct { in_release: []const u8, packages: []const u8 };

/// The lists apt fetched: the one `InRelease` and the `Packages` files, joined in name order.
fn lists(c: Ctx, a: []const u8, cache: []const u8, mirror: []const u8) !Index {
    const dir_path = try c.path(a, "state/lists");
    var dir = try Io.Dir.cwd().openDir(c.io, dir_path, .{ .iterate = true });
    defer dir.close(c.io);
    var names: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(c.io)) |e| if (e.kind == .file) try names.append(
        c.arena,
        try c.arena.dupe(u8, e.name),
    );
    std.mem.sort([]const u8, names.items, {}, struct {
        fn lt(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.order(u8, x, y) == .lt;
        }
    }.lt);
    var in_release: ?[]const u8 = null;
    var packages: std.ArrayList(u8) = .empty;
    for (names.items) |n| {
        const p = try c.path(dir_path, n);
        // PB-05: apt's downloads of the index, which it checked against the archive key.
        if (try point.listUrl(c.arena, mirror, n)) |url| try logged(c, cache, .{
            .url = url,
            .via = url,
            .path = p,
            .against = "InRelease, signed by debian-archive-keyring",
        });
        if (std.mem.endsWith(u8, n, "_InRelease")) {
            if (in_release != null) return error.SeveralIndexes;
            in_release = try c.read(p, 1 << 22);
        } else if (std.mem.endsWith(u8, n, "_binary-amd64_Packages")) {
            try packages.appendSlice(c.arena, try c.read(p, max_index));
            try packages.append(c.arena, '\n');
        }
    }
    return .{ .in_release = in_release orelse return error.NoIndex, .packages = packages.items };
}

/// The packages of priority required and important, each once, in name order.
fn priorityNames(c: Ctx, packages: []const u8) ![]const []const u8 {
    var set: std.StringArrayHashMapUnmanaged(void) = .empty;
    var stanzas = std.mem.splitSequence(u8, packages, "\n\n");
    while (stanzas.next()) |s| {
        var name: ?[]const u8 = null;
        var wanted = false;
        var lines_it = std.mem.splitScalar(u8, s, '\n');
        while (lines_it.next()) |l| {
            if (std.mem.startsWith(u8, l, "Package: ")) name = l["Package: ".len..];
            const req = std.mem.eql(u8, l, "Priority: required");
            if (req or std.mem.eql(u8, l, "Priority: important")) wanted = true;
        }
        if (wanted) if (name) |n| if (pkglist.validName(n)) try set.put(c.arena, n, {});
    }
    const out = try c.arena.dupe([]const u8, set.keys());
    std.mem.sort([]const u8, out, {}, struct {
        fn lt(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.order(u8, x, y) == .lt;
        }
    }.lt);
    return out;
}

/// The names of the lists `files` below `root`, `name=version` when pinned, Zethro's aside.
fn listNames(c: Ctx, root: []const u8, files: []const []const u8) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (files) |f| {
        const text = try c.read(try c.path(root, try c.path("conf/packages", f)), 1 << 20);
        var line_no: usize = 0;
        const l = try pkglist.parse(c.arena, text, &line_no);
        for (l.entries) |e| {
            if (std.mem.startsWith(u8, e.name, "zethro-")) continue;
            try out.append(c.arena, if (e.version) |v|
                try std.fmt.allocPrint(c.arena, "{s}={s}", .{ e.name, v })
            else
                e.name);
        }
    }
    return out.items;
}

/// RL-02: an edition's packages, the union of its two firmwares' resolutions.
fn resolve(
    c: Ctx,
    opts: []const []const u8,
    root: []const u8,
    prio: []const []const u8,
    e: pkglist.Edition,
) ![]const point.Pkg {
    var all: std.ArrayList(point.Pkg) = .empty;
    for ([_]point.Firmware{ .uefi, .bios }) |fw| {
        const files = point.listFiles(e, fw);
        var argv: std.ArrayList([]const u8) = .empty;
        try argv.append(c.arena, "apt-get");
        try argv.appendSlice(c.arena, opts);
        try argv.appendSlice(c.arena, &.{ "-s", "--no-install-recommends", "install" });
        try argv.appendSlice(c.arena, prio);
        try argv.append(c.arena, "linux-image-amd64");
        try argv.appendSlice(c.arena, try listNames(c, root, &files));
        try all.appendSlice(c.arena, try point.installs(c.arena, try c.run(argv.items)));
    }
    return all.items;
}

/// The packages of the netinst's `main` and `contrib` (RL-02; the pool of IN-07's V).
fn netinstPkgs(c: Ctx, iso: []const u8, work: []const u8) ![]const point.Pkg {
    var all: std.ArrayList(point.Pkg) = .empty;
    for ([_][]const u8{ "main", "contrib" }) |comp| {
        const in_iso = try std.fmt.allocPrint(
            c.arena,
            "/dists/trixie/{s}/binary-amd64/Packages.gz",
            .{comp},
        );
        const gz = try std.fmt.allocPrint(c.arena, "{s}/Packages-{s}.gz", .{ work, comp });
        Io.Dir.cwd().deleteFile(c.io, gz) catch |err| if (err != error.FileNotFound) return err;
        _ = try c.run(&.{ "xorriso", "-osirrox", "on", "-indev", iso, "-extract", in_iso, gz });
        const text = try c.run(&.{ "gzip", "-dc", gz });
        try all.appendSlice(c.arena, try point.packagesOf(c.arena, text));
    }
    return all.items;
}

const Opts = struct {
    root: []const u8,
    cache: []const u8,
    user: []const u8,
    commit: bool,
    push: bool,
};

/// RL-03: the three files written, then with `--commit yes` committed on the point branch.
fn write(c: Ctx, o: Opts, pin_text: []const u8, lock_text: []const u8, r: point.Release) !void {
    const cwd = Io.Dir.cwd();
    const zon_path = try c.path(o.root, "build.zig.zon");
    const zon = try point.bumpPatch(c.arena, try c.read(zon_path, 1 << 20));
    const files = [_][2][]const u8{
        .{ "conf/base.zon", pin_text },
        .{
            "conf/packages/pool.lock",
            lock_text,
        },
        .{ "build.zig.zon", zon },
    };
    for (files) |f| try cwd.writeFile(
        c.io,
        .{ .sub_path = try c.path(o.root, f[0]), .data = f[1] },
    );
    if (!o.commit) return;
    var bbuf: [64]u8 = undefined;
    var mbuf: [512]u8 = undefined;
    const br = try point.branch(&bbuf, r);
    _ = try c.run(&.{ "git", "-C", o.root, "checkout", "-q", "-B", br });
    _ = try c.run(&.{ "git", "-C", o.root, "add", "--", files[0][0], files[1][0], files[2][0] });
    _ = try c.run(&.{ "git", "-C", o.root, "commit", "-q", "-m", try point.message(&mbuf, r) });
    try c.w.print("point-release: committed on {s}\n", .{br});
    if (!o.push) return;
    _ = try c.run(&.{ "git", "-C", o.root, "push", "-q", "--force", "origin", br });
    try c.w.print("point-release: pushed {s}\n", .{br});
}

/// RL-02, RL-03: the pin and the lock of the newer point release `n`, as text.
fn repin(
    c: Ctx,
    o: Opts,
    pin: base.Base,
    n: point.Netinst,
    img: base.Image,
    iso: []const u8,
) !Files {
    // apt reads absolute paths alone (E, D10.2).
    const cache = try Io.Dir.cwd().realPathFileAlloc(c.io, o.cache, c.arena);
    const work = try c.path(cache, "point");
    const a = try c.path(work, "apt");
    try aptState(c, a, pin);
    const opts = try aptOpts(c, a, o.user);
    var update: std.ArrayList([]const u8) = .empty;
    try update.append(c.arena, "apt-get");
    try update.appendSlice(c.arena, opts);
    try update.appendSlice(c.arena, &.{ "-q", "update" });
    _ = try c.run(update.items);
    const index = try lists(c, a, o.cache, pin.mirror);
    if (!point.indexVersion(index.in_release, n.release)) return error.IndexNotRelease;
    const day = try point.indexDate(index.in_release);
    const prio = try priorityNames(c, index.packages);
    const server = try resolve(c, opts, o.root, prio, .server);
    const desktop = try resolve(c, opts, o.root, prio, .desktop);
    const on_netinst = try netinstPkgs(c, iso, work);
    var next = pin;
    const r = n.release;
    next.release = try std.fmt.allocPrint(c.arena, "{d}.{d}", .{ r.major, r.minor });
    next.image = img;
    var head: Io.Writer.Allocating = .init(c.arena);
    try point.lockHeader(&head.writer, next, &day.day);
    var lock_text: Io.Writer.Allocating = .init(c.arena);
    const w = &lock_text.writer;
    try point.lock(c.arena, w, head.written(), index.packages, server, desktop, on_netinst);
    var pin_out: Io.Writer.Allocating = .init(c.arena);
    const new: point.New = .{
        .release = n.release,
        .sha256 = n.sha256,
        .day = day.day,
        .snapshot = day.snapshot,
    };
    try point.baseText(&pin_out.writer, pin, new);
    return .{ .pin = pin_out.written(), .lock = lock_text.written() };
}

const Files = struct { pin: []const u8, lock: []const u8 };

fn pointRelease(c: Ctx, o: Opts) !void {
    const cwd = Io.Dir.cwd();
    const limit: Io.Limit = .limited(1 << 20);
    const pin_path = try c.path(o.root, "conf/base.zon");
    const pin_text = try cwd.readFileAllocOptions(c.io, pin_path, c.arena, limit, .of(u8), 0);
    const pin = try base.parse(c.gpa, c.arena, pin_text);
    const pinned = point.parseName(pin.image.name) orelse return error.BadPin;
    const sums_dir = try c.path(o.cache, "point/current");
    try cwd.createDirPath(c.io, sums_dir);
    const n = try current(c, o.cache, sums_dir);
    switch (point.compare(pinned, n.release)) {
        .current => return c.w.print("point-release: {s} is current\n", .{n.name}),
        .older, .other_major => {
            try c.w.print("point-release: {s} is not after {s}\n", .{ n.name, pin.image.name });
            return error.NotNewer;
        },
        .newer => {},
    }
    var ubuf: [128]u8 = undefined;
    const url = try point.imageUrl(&ubuf, n.release);
    const img: base.Image = .{ .name = n.name, .sha256 = n.sha256, .url = url };
    const iso = try fetch_run.ensure(c.gpa, c.arena, c.io, c.w, o.cache, img);
    const files = try repin(c, o, pin, n, img, iso);
    try write(c, o, files.pin, files.lock, n.release);
    try c.w.print("point-release: pinned {s}\n", .{n.name});
}

/// `release point --root DIR --cache DIR --user NAME [--commit yes|no] [--push yes|no]`.
pub fn command(c: Ctx, argv: []const []const u8) !void {
    const raw = try args.pairs(enum { root, cache, user, commit, push }, argv);
    const yes_no = enum { yes, no };
    const commit = if (raw.get(.commit)) |v| (try args.oneOf(yes_no, v)) == .yes else false;
    const push = if (raw.get(.push)) |v| (try args.oneOf(yes_no, v)) == .yes else false;
    if (push and !commit) return error.PushWithoutCommit;
    try pointRelease(c, .{
        .root = try args.path(try args.need(raw.get(.root))),
        .cache = try args.path(try args.need(raw.get(.cache))),
        .user = try args.user(try args.need(raw.get(.user))),
        .commit = commit,
        .push = push,
    });
}

pub fn ctx(gpa: std.mem.Allocator, arena: std.mem.Allocator, io: Io, w: *Io.Writer) Ctx {
    return .{ .gpa = gpa, .arena = arena, .io = io, .w = w };
}
