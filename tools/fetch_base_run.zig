// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The fetch of `fetch_base.zig` run on the build machine: the base image in the cache, kept
//! when it matches its pin, fetched once otherwise (08-pipeline PB-05).
//!
//! Invariants: as `fetch_base.zig`; a part file is named after the process and renamed only
//! after its digest matched, so two builds at once never see half a file.

const std = @import("std");
const Io = std.Io;
const base = @import("base.zig");
const fetch = @import("fetch_base.zig");
const sha256 = @import("sha256.zig");
const args = @import("args.zig");

const Out = struct { ok: bool, out: []const u8, err: []const u8 };

fn run(gpa: std.mem.Allocator, arena: std.mem.Allocator, io: Io, argv: []const []const u8) !Out {
    const res = try std.process.run(gpa, io, .{
        .argv = argv,
        .stdout_limit = .limited(1 << 16),
        .stderr_limit = .limited(1 << 16),
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    return .{
        .ok = res.term.success(),
        .out = try arena.dupe(u8, res.stdout),
        .err = try arena.dupe(u8, res.stderr),
    };
}

fn now(io: Io) i64 {
    return @intCast(@divFloor(Io.Clock.real.now(io).nanoseconds, std.time.ns_per_s));
}

/// Fetches `url` to `to` through a part file; returns the URL it came from.
fn get(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    url: []const u8,
    to: []const u8,
) ![]const u8 {
    const part = try std.fmt.allocPrint(arena, "{s}.{d}.part", .{ to, std.os.linux.getpid() });
    try w.print("image: base: fetching {s}\n", .{url});
    const r = try run(gpa, arena, io, &fetch.curlArgv(url, part));
    if (!r.ok) {
        try w.print("image: curl {s}: {f}\n", .{ url, std.ascii.hexEscape(r.err, .upper) });
        return error.FetchFailed;
    }
    try Io.Dir.rename(Io.Dir.cwd(), part, Io.Dir.cwd(), to, io);
    return r.out;
}

pub const Logged = struct {
    url: []const u8,
    via: []const u8,
    path: []const u8,
    against: []const u8,
};

/// PB-05: the line of one download in the fetch log.
pub fn log(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    cache: []const u8,
    l: Logged,
) !void {
    const url, const via, const path, const against = .{ l.url, l.via, l.path, l.against };
    const st = try Io.Dir.cwd().statFile(io, path, .{});
    const digest = try sha256.file(gpa, io, Io.Dir.cwd(), path);
    var line: Io.Writer.Allocating = .init(arena);
    try fetch.logLine(&line.writer, now(io), url, via, st.size, digest, against);
    try fetch.appendLog(io, cache, line.written());
}

/// The base image of `img` in the cache: its path, after it matched the pin.
pub fn ensure(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    cache: []const u8,
    img: base.Image,
) ![]const u8 {
    const cwd = Io.Dir.cwd();
    const d = try fetch.dir(arena, cache, img);
    try cwd.createDirPath(io, d);
    const iso = try std.fmt.allocPrint(arena, "{s}/{s}", .{ d, img.name });
    var pin: [32]u8 = undefined;
    _ = std.fmt.hexToBytes(&pin, img.sha256) catch return error.BadImage;
    if (sha256.matches(gpa, io, cwd, iso, pin)) |same| {
        if (same) return iso;
    } else |err| if (err != error.FileNotFound) return err;
    // The signed sums first: the authority for the image (PB-05).
    const sums = try std.fmt.allocPrint(arena, "{s}/SHA256SUMS", .{d});
    const sign = try std.fmt.allocPrint(arena, "{s}/SHA256SUMS.sign", .{d});
    for ([_][]const u8{ sums, sign }) |p| {
        const file = std.fs.path.basename(p);
        const url = try std.fmt.allocPrint(arena, "{s}/{s}", .{ img.url, file });
        const via = try get(gpa, arena, io, w, url, p);
        const against = "the signature of the CD signing key";
        try log(gpa, arena, io, cache, .{ .url = url, .via = via, .path = p, .against = against });
    }
    const check = try run(gpa, arena, io, &fetch.gpgvArgv(sign, sums));
    if (!check.ok or !fetch.goodSignature(check.err)) {
        try w.print("image: base: SHA256SUMS not signed by {s}:\n{f}\n", .{
            fetch.cd_key, std.ascii.hexEscape(check.err, .upper),
        });
        return error.BadSignature;
    }
    const text = try cwd.readFileAlloc(io, sums, arena, .limited(1 << 16));
    const listed = fetch.sumsHex(text, img.name) orelse return error.NotInSums;
    if (!std.mem.eql(u8, listed, img.sha256)) return error.PinNotSigned;
    // The image from wherever the host sends it, checked against the signed digest.
    const url = try std.fmt.allocPrint(arena, "{s}/{s}", .{ img.url, img.name });
    const part = try std.fmt.allocPrint(arena, "{s}.got", .{iso});
    const via = try get(gpa, arena, io, w, url, part);
    const path = url["https://cdimage.debian.org".len..];
    if (!fetch.mirrorOk(via, path) or !try sha256.matches(gpa, io, cwd, part, pin)) {
        try cwd.deleteFile(io, part);
        return error.BaseChecksum;
    }
    try Io.Dir.rename(cwd, part, cwd, iso, io);
    const against = "the signed SHA256SUMS";
    try log(gpa, arena, io, cache, .{ .url = url, .via = via, .path = iso, .against = against });
    try w.print("image: base: {s} via {s}\n", .{ iso, via });
    return iso;
}

/// `image fetch-base --cache DIR --root DIR`: the base image of `conf/base.zon` once (PB-05).
pub fn command(init: std.process.Init, w: *Io.Writer, argv: []const []const u8) !void {
    const arena = init.arena.allocator();
    const raw = try args.pairs(enum { cache, root }, argv);
    const cache = try args.path(try args.need(raw.get(.cache)));
    const root_path = try args.path(try args.need(raw.get(.root)));
    var root = try Io.Dir.cwd().openDir(init.io, root_path, .{});
    defer root.close(init.io);
    const limit: Io.Limit = .limited(1 << 20);
    const text = try root.readFileAllocOptions(init.io, "conf/base.zon", arena, limit, .of(u8), 0);
    const pin = try base.parse(init.gpa, arena, text);
    const iso = try ensure(init.gpa, arena, init.io, w, cache, pin.image);
    try w.print("image: base: {s}\n", .{iso});
}
