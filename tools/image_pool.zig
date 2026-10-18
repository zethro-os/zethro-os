// SPDX-License-Identifier: BSD-2-Clause
//! The pool of an image (03-installer IN-02, IN-07; 08-pipeline sec. 2 step 2): the
//! `zethro-setup` package on every image, and on a test image the packages of
//! `conf/packages/pool.lock`. A locked file is taken from the cache when its SHA-256 matches,
//! fetched once from the mirror of `conf/base.zon` otherwise, and checked again before it is
//! staged; the image gets the files, its own lock and `SHA256SUMS` for `late.sh`.
//!
//! Invariants: no file enters the stage tree before its SHA-256 matched (SC-03); `curl`
//! runs by argument vector, HTTPS only, to the validated mirror and a path the lock's
//! allow-list accepted (ZT-03, ZT-04); writes stay under the cache directory (SC-11).

const std = @import("std");
const Io = std.Io;
const poollock = @import("poollock.zig");
const sha256 = @import("sha256.zig");
const upstream = @import("upstream.zig");

const max_lock = 1 << 20;

pub const Input = struct {
    /// The parsed `conf/packages/pool.lock`, or no entries for a product image.
    locked: []const poollock.Entry,
    /// `<cache>/archive/pool`, where fetched files are kept.
    cache_pool: []const u8,
    /// The mirror of `conf/base.zon`, validated by `base.zig`.
    mirror: []const u8,
    /// The `zethro-setup` package built by `zig build`.
    setup_deb: []const u8,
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
        try ensure(gpa, arena, io, w, e, cached, in.mirror);
        try copyChecked(gpa, io, cached, try join(arena, in.out, e.basename()), e.sha256);
        try entries.append(arena, e);
    }
    const setup = try setupEntry(gpa, arena, io, in.setup_deb);
    try copyChecked(gpa, io, in.setup_deb, try join(arena, in.out, setup.basename()), setup.sha256);
    try entries.append(arena, setup);

    var text: Io.Writer.Allocating = .init(arena);
    try poollock.write(&text.writer, entries.items);
    try put(io, try join(arena, in.out, "pool.lock"), text.written());
    text.clearRetainingCapacity();
    try poollock.writeSums(&text.writer, entries.items);
    try put(io, try join(arena, in.out, "SHA256SUMS"), text.written());
    try w.print("image: pool: {d} packages\n", .{entries.items.len});
}

/// The locked file at `cached`: kept when its SHA-256 matches, fetched otherwise into a
/// `.part` file that is renamed only after it matched.
fn ensure(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    e: poollock.Entry,
    cached: []const u8,
    mirror: []const u8,
) !void {
    const cwd = Io.Dir.cwd();
    if (sha256.matches(gpa, io, cwd, cached, e.sha256)) |same| {
        if (same) return;
    } else |err| if (err != error.FileNotFound) return err;
    const part = try std.fmt.allocPrint(arena, "{s}.part", .{cached});
    const url = try std.fmt.allocPrint(arena, "{s}/{s}", .{ mirror, e.filename });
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

/// The lock entry of the built `zethro-setup` package, from its file name
/// `zethro-setup_<version>_amd64.deb`.
pub fn setupEntry(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    deb: []const u8,
) !poollock.Entry {
    const name = std.fs.path.basename(deb);
    const prefix = "zethro-setup_";
    const suffix = "_amd64.deb";
    if (!std.mem.startsWith(u8, name, prefix) or !std.mem.endsWith(u8, name, suffix))
        return error.BadSetupPackage;
    const filename = try std.fmt.allocPrint(arena, "pool/main/z/zethro-setup/{s}", .{name});
    if (!poollock.validFilename(filename, "zethro-setup")) return error.BadSetupPackage;
    const st = try Io.Dir.cwd().statFile(io, deb, .{});
    return .{
        .package = "zethro-setup",
        .version = name[prefix.len .. name.len - suffix.len],
        .filename = filename,
        .size = st.size,
        .sha256 = try sha256.file(gpa, io, Io.Dir.cwd(), deb),
    };
}

/// The `SHA256SUMS` lines of the upstream archives, for `late.sh` (02-base UP-04).
pub fn upstreamSums(w: *Io.Writer, archives: []const upstream.Archive) Io.Writer.Error!void {
    _ = w;
    _ = archives;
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

test "setupEntry reads the version from the package file name" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const deb = "zethro-setup_0.2.0_amd64.deb";
    try tmp.dir.writeFile(testing.io, .{ .sub_path = deb, .data = "abc" });
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const path = try tmp.dir.realPathFileAlloc(testing.io, deb, a.allocator());
    const e = try setupEntry(testing.allocator, a.allocator(), testing.io, path);
    try testing.expectEqualStrings("0.2.0", e.version);
    try testing.expectEqualStrings("pool/main/z/zethro-setup/" ++ deb, e.filename);
    try testing.expectEqual(@as(u64, 3), e.size);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "other_1_amd64.deb", .data = "abc" });
    const other = try tmp.dir.realPathFileAlloc(testing.io, "other_1_amd64.deb", a.allocator());
    const refused = setupEntry(testing.allocator, a.allocator(), testing.io, other);
    try testing.expectError(error.BadSetupPackage, refused);
}

test "upstreamSums: one sha256sum line per archive, by its file name" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try upstreamSums(&out.writer, &.{.{
        .name = "starship",
        .version = "1.26.0",
        .url_dir = "https://github.com/starship/starship/releases/download/v1.26.0",
        .asset = "starship-x86_64-unknown-linux-musl.tar.gz",
        .sha256 = "b7c232b0e8249d8e55a40beb79c5c43a7d370f3f9408bd215deb0170daeaadf3",
        .file = "starship-1.26.0-x86_64-unknown-linux-musl.tar.gz",
        .path = "/opt/starship",
    }});
    try testing.expectEqualStrings(
        "b7c232b0e8249d8e55a40beb79c5c43a7d370f3f9408bd215deb0170daeaadf3" ++
            "  starship-1.26.0-x86_64-unknown-linux-musl.tar.gz\n",
        out.written(),
    );
}
