// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `publish.zig` (08-pipeline RL-07), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const publish = @import("publish.zig");

const testing = std.testing;

/// `pair` repeated 32 times: a SHA-256 in hex.
fn hex(comptime pair: *const [2]u8) *const [64]u8 {
    const text = comptime blk: {
        var out: [64]u8 = undefined;
        for (0..32) |i| @memcpy(out[2 * i ..][0..2], pair);
        break :blk out;
    };
    return &text;
}

const hex_a = hex("aa");
const hex_b = hex("bb");

test "parse: MANIFEST lines by allow-list" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const text = hex_a ++ "  dists/zethro/InRelease\n" ++ hex_b ++ "  pool/main/z/x/x_1_all.deb\n";
    const got = try publish.parse(a.allocator(), text);
    try testing.expectEqual(@as(usize, 2), got.len);
    try testing.expectEqualStrings("dists/zethro/InRelease", got[0].path);
    const bad = [_][]const u8{
        hex_a ++ "  ../etc/passwd\n",
        hex_a ++ "  /abs\n",
        hex_a ++ "  a//b\n",
        hex_a ++ "  a/./b\n",
        hex_a ++ " one-space\n",
        hex("zz") ++ "  x\n",
        hex_a ++ "  sp ace\n",
        hex_a ++ "  x\n" ++ hex_b ++ "  x\n",
    };
    for (bad) |b| try testing.expectError(error.BadManifest, publish.parse(a.allocator(), b));
}

test "order: pool and images first, then dists, Release and InRelease last (RL-07)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    var entries = [_]publish.Entry{
        .{ .hex = hex_a, .path = "dists/zethro/InRelease" },
        .{ .hex = hex_a, .path = "dists/zethro/Release" },
        .{ .hex = hex_a, .path = "dists/zethro/main/binary-amd64/Packages" },
        .{ .hex = hex_a, .path = "images/0.9.1/SHA256SUMS" },
        .{ .hex = hex_a, .path = "pool/main/z/x/x_1_all.deb" },
    };
    publish.order(&entries);
    const want = [_][]const u8{
        "images/0.9.1/SHA256SUMS",
        "pool/main/z/x/x_1_all.deb",
        "dists/zethro/main/binary-amd64/Packages",
        "dists/zethro/Release",
        "dists/zethro/InRelease",
    };
    for (want, entries) |w, e| try testing.expectEqualStrings(w, e.path);
}

test "replaceable: only the indexes of dists/ may change at a path (RP-03)" {
    try testing.expect(publish.replaceable("dists/zethro/InRelease"));
    try testing.expect(publish.replaceable("dists/zethro/main/binary-amd64/Packages"));
    try testing.expect(!publish.replaceable("pool/main/z/x/x_1_all.deb"));
    try testing.expect(!publish.replaceable("images/0.9.1/SHA256SUMS"));
    try testing.expect(!publish.replaceable("distsx/y"));
}

test "publish: lands the staged files, again without change, and refuses a changed one" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = testing.io;
    const files = [_][2][]const u8{
        .{ "repo/pool/main/z/x/x_1_all.deb", "deb\n" },
        .{ "repo/dists/zethro/InRelease", "signed\n" },
    };
    for (files) |f| {
        try tmp.dir.createDirPath(io, std.fs.path.dirname(f[0]).?);
        try tmp.dir.writeFile(io, .{ .sub_path = f[0], .data = f[1] });
    }
    const sha = std.crypto.hash.sha2.Sha256;
    var manifest: std.Io.Writer.Allocating = .init(a.allocator());
    for ([_]usize{ 1, 0 }) |i| {
        var d: [32]u8 = undefined;
        sha.hash(files[i][1], &d, .{});
        try manifest.writer.print("{x}  {s}\n", .{ &d, files[i][0]["repo/".len..] });
    }
    try tmp.dir.writeFile(io, .{ .sub_path = "MANIFEST", .data = manifest.written() });
    const root = try std.fmt.allocPrint(a.allocator(), ".zig-cache/tmp/{s}", .{tmp.sub_path});
    const to = try std.fmt.allocPrint(a.allocator(), "{s}/www", .{root});
    var out: std.Io.Writer.Allocating = .init(a.allocator());
    const c: publish.Ctx = .{
        .gpa = testing.allocator,
        .arena = a.allocator(),
        .io = io,
        .w = &out.writer,
    };
    try publish.command(c, &.{ "--from", root, "--to", to });
    try publish.command(c, &.{ "--from", root, "--to", to });
    try testing.expect(std.mem.indexOf(u8, out.written(), "2 files below") != null);
    try testing.expect(std.mem.indexOf(u8, out.written(), "2 already there") != null);
    // A published package with other contents at the same path: refused, nothing written.
    try tmp.dir.writeFile(io, .{ .sub_path = "www/pool/main/z/x/x_1_all.deb", .data = "other\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "www/dists/zethro/InRelease", .data = "old\n" });
    try testing.expectError(
        error.PublishedFileChanged,
        publish.command(c, &.{ "--from", root, "--to", to }),
    );
    const kept = try tmp.dir.readFileAlloc(
        io,
        "www/dists/zethro/InRelease",
        a.allocator(),
        .limited(64),
    );
    try testing.expectEqualStrings("old\n", kept);
}
