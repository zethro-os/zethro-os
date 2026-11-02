// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The pools of an image (03-installer IN-02, IN-07; 08-pipeline sec. 2 step 2): the packages
//! of `conf/packages/pool.lock` in the image's package repository, at the `Filename` of their
//! entries; the Zethro packages, and on a test image the upstream archives, in `/zethro/pool`
//! with its own lock and `SHA256SUMS` for `late.sh`. A locked file is taken from the cache when
//! its SHA-256 matches, fetched once from the mirror of `conf/base.zon` otherwise, each fetch
//! a line of the fetch log (PB-05), and checked again before it is staged.
//!
//! Invariants: no file enters the stage tree before its SHA-256 matched (SC-03); `curl`
//! runs by argument vector, HTTPS only, to the validated mirror and a path the lock's
//! allow-list accepted (ZT-03, ZT-04); writes stay under the cache directory (SC-11).

const std = @import("std");
const Io = std.Io;
const pkg = @import("pkg.zig");
const fetch = @import("fetch_base.zig");
const poollock = @import("poollock.zig");
const sha256 = @import("sha256.zig");
const upstream = @import("upstream.zig");

const max_lock = 1 << 20;

pub const Input = struct {
    /// The entries of `conf/packages/pool.lock` the image's edition needs.
    locked: []const poollock.Entry,
    /// `<stage>/debian`, the root of the pool in the image's package repository (IN-07).
    repo_out: []const u8,
    /// The cache, for the fetch log.
    cache: []const u8,
    /// `<cache>/archive/pool`, where fetched files are kept.
    cache_pool: []const u8,
    /// The mirror of `conf/base.zon`, validated by `base.zig`.
    mirror: []const u8,
    /// The Zethro packages built by `zig build` (`zethro-setup`, `zethro-doctor`).
    debs: []const []const u8,
    /// The upstream archives of `conf/upstream.zon` (02-base UP-04), on a test image.
    archives: []const upstream.Archive,
    /// `<cache>/archive/upstream`, where fetched archives are kept.
    cache_upstream: []const u8,
    /// `<stage>/zethro/pool`.
    out: []const u8,
};

/// Stages the pool of `in`; reports fetches and the count to `w`.
pub fn stage(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    in: Input,
) !void {
    const cwd = Io.Dir.cwd();
    try cwd.createDirPath(io, in.out);
    try cwd.createDirPath(io, in.cache_pool);
    var entries: std.ArrayList(poollock.Entry) = .empty;
    for (in.locked) |e| {
        const cached = try join(arena, in.cache_pool, e.basename());
        try ensure(gpa, arena, io, w, e, cached, in);
        const to = try join(arena, in.repo_out, e.filename);
        try cwd.createDirPath(io, std.fs.path.dirname(to).?);
        try copyChecked(gpa, io, cached, to, e.sha256);
    }
    for (in.debs) |deb| {
        const e = try zethroEntry(gpa, arena, io, deb);
        try copyChecked(gpa, io, deb, try join(arena, in.out, e.basename()), e.sha256);
        try entries.append(arena, e);
    }
    try cwd.createDirPath(io, in.cache_upstream);
    for (in.archives) |a| {
        const cached = try join(arena, in.cache_upstream, a.file);
        try ensureUpstream(gpa, arena, io, w, a, cached);
        try copyChecked(gpa, io, cached, try join(arena, in.out, a.file), try hex32(a.sha256));
    }

    var text: Io.Writer.Allocating = .init(arena);
    try poollock.write(&text.writer, entries.items);
    try put(io, try join(arena, in.out, "pool.lock"), text.written());
    text.clearRetainingCapacity();
    try poollock.writeSums(&text.writer, entries.items);
    try upstreamSums(&text.writer, in.archives);
    try put(io, try join(arena, in.out, "SHA256SUMS"), text.written());
    try w.print(
        "image: pool: {d} packages in the image's repository, {d} Zethro packages, " ++
            "{d} upstream archives\n",
        .{ in.locked.len, entries.items.len, in.archives.len },
    );
}

/// The locked file at `cached`: kept when its SHA-256 matches, fetched otherwise into a
/// part file of this process (`partPath`) that is renamed only after it matched.
fn ensure(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    e: poollock.Entry,
    cached: []const u8,
    in: Input,
) !void {
    const cwd = Io.Dir.cwd();
    if (sha256.matches(gpa, io, cwd, cached, e.sha256)) |same| {
        if (same) return;
    } else |err| if (err != error.FileNotFound) return err;
    const part = try partPath(arena, cached, std.os.linux.getpid());
    const url = try std.fmt.allocPrint(arena, "{s}/{s}", .{ in.mirror, e.filename });
    try w.print("image: pool: fetching {s}\n", .{e.filename});
    const res = try std.process.run(gpa, io, .{
        .argv = &.{ "curl", "--proto", "=https", "--tlsv1.2", "-sS", "-f", "-o", part, url },
        .stdout_limit = .limited(1 << 16),
        .stderr_limit = .limited(1 << 16),
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    if (!res.term.success()) {
        try w.print("image: curl {s}: {f}\n", .{ url, std.ascii.hexEscape(res.stderr, .upper) });
        return error.FetchFailed;
    }
    if (!try sha256.matches(gpa, io, cwd, part, e.sha256)) {
        try cwd.deleteFile(io, part);
        return error.PoolChecksumMismatch;
    }
    try Io.Dir.rename(cwd, part, cwd, cached, io);
    // PB-05: the fetch log.
    var line: Io.Writer.Allocating = .init(arena);
    const secs = @divFloor(Io.Clock.real.now(io).nanoseconds, std.time.ns_per_s);
    try fetch.logLine(&line.writer, @intCast(secs), url, url, e.size, e.sha256, "pool.lock");
    try fetch.appendLog(io, in.cache, line.written());
}

/// The file a fetch writes before its rename: named after the process, since the two test
/// images build at once and may fetch the same file (09-testing sec. 3).
pub fn partPath(arena: std.mem.Allocator, cached: []const u8, pid: i32) ![]const u8 {
    return std.fmt.allocPrint(arena, "{s}.{d}.part", .{ cached, pid });
}

/// Copies `from` to `to` and checks the copy, so what the image gets is what was checked.
fn copyChecked(
    gpa: std.mem.Allocator,
    io: Io,
    from: []const u8,
    to: []const u8,
    want: [32]u8,
) !void {
    const cwd = Io.Dir.cwd();
    try Io.Dir.copyFile(cwd, from, cwd, to, io, .{});
    if (!try sha256.matches(gpa, io, cwd, to, want)) return error.PoolChecksumMismatch;
}

/// An upstream archive in the cache: kept when its SHA-256 matches the pin, fetched otherwise
/// from its URL, whose host `upstream.validate` accepted, and renamed only after it matched.
fn ensureUpstream(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    a: upstream.Archive,
    cached: []const u8,
) !void {
    const cwd = Io.Dir.cwd();
    const want = try hex32(a.sha256);
    if (sha256.matches(gpa, io, cwd, cached, want)) |same| {
        if (same) return;
    } else |err| if (err != error.FileNotFound) return err;
    const part = try partPath(arena, cached, std.os.linux.getpid());
    const link = try upstream.url(arena, a);
    try w.print("image: upstream: fetching {s}\n", .{link});
    const res = try std.process.run(gpa, io, .{
        .argv = &.{ "curl", "--proto", "=https", "--tlsv1.2", "-sS", "-f", "-L", "-o", part, link },
        .stdout_limit = .limited(1 << 16),
        .stderr_limit = .limited(1 << 16),
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    if (!res.term.success()) return error.FetchFailed;
    if (!try sha256.matches(gpa, io, cwd, part, want)) {
        try cwd.deleteFile(io, part);
        return error.UpstreamChecksumMismatch;
    }
    try Io.Dir.rename(cwd, part, cwd, cached, io);
}

fn hex32(s: []const u8) ![32]u8 {
    var out: [32]u8 = undefined;
    _ = try std.fmt.hexToBytes(&out, s);
    return out;
}

/// The lock entry of a built Zethro package, from its file name `<name>_<version>_amd64.deb`
/// with a name of `pkg.zig`'s table.
pub fn zethroEntry(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    deb: []const u8,
) !poollock.Entry {
    const name = std.fs.path.basename(deb);
    const cut = std.mem.indexOfScalar(u8, name, '_') orelse return error.BadZethroPackage;
    const package = name[0..cut];
    const which = std.meta.stringToEnum(pkg.Package, package) orelse return error.BadZethroPackage;
    // The theme and the examples have no binary: architecture all.
    const all = std.mem.eql(u8, pkg.spec(which).arch, "all");
    const suffix = if (all) "_all.deb" else "_amd64.deb";
    if (!std.mem.endsWith(u8, name, suffix)) return error.BadZethroPackage;
    const filename = try std.fmt.allocPrint(arena, "pool/main/z/{s}/{s}", .{ package, name });
    if (!poollock.validFilename(filename, package)) return error.BadZethroPackage;
    const st = try Io.Dir.cwd().statFile(io, deb, .{});
    return .{
        .package = package,
        .version = name[package.len + 1 .. name.len - suffix.len],
        .filename = filename,
        .size = st.size,
        .sha256 = try sha256.file(gpa, io, Io.Dir.cwd(), deb),
    };
}

/// The `SHA256SUMS` lines of the upstream archives, for `late.sh` (02-base UP-04).
pub fn upstreamSums(w: *Io.Writer, archives: []const upstream.Archive) Io.Writer.Error!void {
    for (archives) |a| try w.print("{s}  {s}\n", .{ a.sha256, a.file });
}

/// Reads and parses the lock of the repository.
pub fn readLock(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
) !poollock.Lock {
    const text = try root.readFileAlloc(io, "conf/packages/pool.lock", arena, .limited(max_lock));
    var line_no: usize = 0;
    return poollock.parse(gpa, text, &line_no);
}

fn put(io: Io, path: []const u8, data: []const u8) !void {
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = data });
}

fn join(arena: std.mem.Allocator, a: []const u8, b: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "{s}/{s}", .{ a, b });
}

const testing = std.testing;

test "partPath: one part file per process, so two image builds never write the same one" {
    var a: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer a.deinit();
    const p = try partPath(a.allocator(), "/c/archive/pool/x_1_amd64.deb", 4242);
    try std.testing.expectEqualStrings("/c/archive/pool/x_1_amd64.deb.4242.part", p);
}

test "zethroEntry reads the package and version from the file name" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const deb = "zethro-setup_0.2.0_amd64.deb";
    try tmp.dir.writeFile(testing.io, .{ .sub_path = deb, .data = "abc" });
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const path = try tmp.dir.realPathFileAlloc(testing.io, deb, a.allocator());
    const e = try zethroEntry(testing.allocator, a.allocator(), testing.io, path);
    try testing.expectEqualStrings("0.2.0", e.version);
    try testing.expectEqualStrings("pool/main/z/zethro-setup/" ++ deb, e.filename);
    try testing.expectEqual(@as(u64, 3), e.size);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "other_1_amd64.deb", .data = "abc" });
    const other = try tmp.dir.realPathFileAlloc(testing.io, "other_1_amd64.deb", a.allocator());
    const refused = zethroEntry(testing.allocator, a.allocator(), testing.io, other);
    try testing.expectError(error.BadZethroPackage, refused);
    // The theme: architecture all, and only that.
    const theme = "zethro-theme_0.2.0_all.deb";
    try tmp.dir.writeFile(testing.io, .{ .sub_path = theme, .data = "abc" });
    const t = try tmp.dir.realPathFileAlloc(testing.io, theme, a.allocator());
    const te = try zethroEntry(testing.allocator, a.allocator(), testing.io, t);
    try testing.expectEqualStrings("pool/main/z/zethro-theme/" ++ theme, te.filename);
    try testing.expectEqualStrings("0.2.0", te.version);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "zethro-setup_1_all.deb", .data = "abc" });
    const all = try tmp.dir.realPathFileAlloc(testing.io, "zethro-setup_1_all.deb", a.allocator());
    const wrong = zethroEntry(testing.allocator, a.allocator(), testing.io, all);
    try testing.expectError(error.BadZethroPackage, wrong);
    // The examples: architecture all as well (05-shell-tools DV-01).
    const ex = "zethro-examples_0.2.0_all.deb";
    try tmp.dir.writeFile(testing.io, .{ .sub_path = ex, .data = "abc" });
    const x = try tmp.dir.realPathFileAlloc(testing.io, ex, a.allocator());
    const xe = try zethroEntry(testing.allocator, a.allocator(), testing.io, x);
    try testing.expectEqualStrings("pool/main/z/zethro-examples/" ++ ex, xe.filename);
    // The keyring: architecture amd64, it holds the verifier (08-pipeline RP-10).
    const kr = "zethro-keyring_0.7.0_amd64.deb";
    try tmp.dir.writeFile(testing.io, .{ .sub_path = kr, .data = "abc" });
    const k = try tmp.dir.realPathFileAlloc(testing.io, kr, a.allocator());
    const ke = try zethroEntry(testing.allocator, a.allocator(), testing.io, k);
    try testing.expectEqualStrings("pool/main/z/zethro-keyring/" ++ kr, ke.filename);
}

test "upstreamSums: one sha256sum line per archive, by its file name" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try upstreamSums(&out.writer, &.{.{
        .name = "starship",
        .version = "1.27.0",
        .url_dir = "https://github.com/starship/starship/releases/download/v1.27.0",
        .asset = "starship-x86_64-unknown-linux-musl.tar.gz",
        .sha256 = "10c8eb4cb3b761d9bf59ea828444c2dab36c900b7d69a69e08814b286969df89",
        .file = "starship-1.27.0-x86_64-unknown-linux-musl.tar.gz",
        .path = "/opt/starship",
        .edition = .both,
        .strip = 0,
        .program = "starship",
    }});
    try testing.expectEqualStrings(
        "10c8eb4cb3b761d9bf59ea828444c2dab36c900b7d69a69e08814b286969df89" ++
            "  starship-1.27.0-x86_64-unknown-linux-musl.tar.gz\n",
        out.written(),
    );
}
