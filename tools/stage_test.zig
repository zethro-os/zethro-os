// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `stage.zig` (08-pipeline RL-04 to RL-06), kept apart so each file stays
//! within STANDARD CS-04.

const std = @import("std");
const stage = @import("stage.zig");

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

test "tagIs: git describe names exactly the version's tag (RL-04)" {
    try testing.expect(stage.tagIs("v0.9.1\n", "0.9.1"));
    try testing.expect(!stage.tagIs("v0.9.1-2-gdeadbee\n", "0.9.1"));
    try testing.expect(!stage.tagIs("v0.9.10\n", "0.9.1"));
    try testing.expect(!stage.tagIs("0.9.1\n", "0.9.1"));
    try testing.expect(!stage.tagIs("", "0.9.1"));
}

test "validVersion: three numbers" {
    try testing.expect(stage.validVersion("1.0.0"));
    try testing.expect(stage.validVersion("0.9.12"));
    const bad = [_][]const u8{ "1.0", "1.0.0.0", "1..0", "v1.0.0", "1.0.0-rc1", "", "1.0.a" };
    for (bad) |b| try testing.expect(!stage.validVersion(b));
}

test "sums: SHA256SUMS of the images, sorted by name" {
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    const files = [_]stage.Sum{
        .{ .name = "zethro-os-0.9-server-amd64.iso", .sha256 = @as([32]u8, @splat(0x11)) },
        .{ .name = "zethro-os-0.9-desktop-amd64.iso", .sha256 = @as([32]u8, @splat(0x22)) },
    };
    var sorted = files;
    try stage.sums(&w.writer, &sorted);
    try testing.expectEqualStrings(
        hex("22") ++ "  zethro-os-0.9-desktop-amd64.iso\n" ++
            hex("11") ++ "  zethro-os-0.9-server-amd64.iso\n",
        w.written(),
    );
}

test "manifest: SHA-256, two spaces and the path of each file, sorted by path (RL-05)" {
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    var files = [_]stage.Sum{
        .{
            .name = "pool/main/z/zethro-setup/zethro-setup_0.9.1_amd64.deb",
            .sha256 = @as([32]u8, @splat(0xab)),
        },
        .{ .name = "dists/zethro/InRelease", .sha256 = @as([32]u8, @splat(0x01)) },
        .{ .name = "images/0.9.1/SHA256SUMS", .sha256 = @as([32]u8, @splat(0x02)) },
    };
    try stage.sums(&w.writer, &files);
    var it = std.mem.splitScalar(u8, w.written(), '\n');
    try testing.expect(std.mem.endsWith(u8, it.next().?, "  dists/zethro/InRelease"));
    try testing.expect(std.mem.endsWith(u8, it.next().?, "  images/0.9.1/SHA256SUMS"));
    try testing.expect(std.mem.endsWith(u8, it.next().?, "_0.9.1_amd64.deb"));
}

test "imagesDir: images/<release>/, the full version (RL-05)" {
    var buf: [64]u8 = undefined;
    try testing.expectEqualStrings("images/0.9.1", try stage.imagesDir(&buf, "0.9.1"));
}

test "doneLine: the release's last line names the key (RL-06)" {
    var buf: [128]u8 = undefined;
    try testing.expectEqualStrings(
        "release: 0.9.1 staged, signed by 0123456789ABCDEF0123456789ABCDEF01234567\n",
        try stage.doneLine(&buf, "0.9.1", "0123456789ABCDEF0123456789ABCDEF01234567"),
    );
}

/// A release of fake files staged below `tmp`; the names in `images/1.0.2/` and the sums.
const Staged = struct { names: []const []const u8, sums: []const u8 };

const desktop = "zethro-os-1.0.2-desktop-amd64.iso";

fn staged(a: std.mem.Allocator, tmp: *testing.TmpDir) !Staged {
    const io = testing.io;
    const files = [_][2][]const u8{
        .{ "in/zethro-os-1.0.2-server-amd64.iso", "server\n" },
        .{ "in/" ++ desktop, "desktop\n" },
        .{ "in/key.pgp", "key\n" },
        .{ "in/zethro-verify", "binary\n" },
        .{ "in/repo/pool/x.deb", "deb\n" },
    };
    for (files) |f| {
        try tmp.dir.createDirPath(io, std.fs.path.dirname(f[0]).?);
        try tmp.dir.writeFile(io, .{ .sub_path = f[0], .data = f[1] });
    }
    const root = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    var out: std.Io.Writer.Allocating = .init(a);
    const c: stage.Ctx = .{ .gpa = testing.allocator, .arena = a, .io = io, .w = &out.writer };
    try stage.command(c, &.{
        "--version",  "1.0.2",
        "--key",      try std.fmt.allocPrint(a, "{s}/in/key.pgp", .{root}),
        "--repo",     try std.fmt.allocPrint(a, "{s}/in/repo", .{root}),
        "--server",   try std.fmt.allocPrint(a, "{s}/in/zethro-os-1.0.2-server-amd64.iso", .{root}),
        "--desktop",  try std.fmt.allocPrint(a, "{s}/in/{s}", .{ root, desktop }),
        "--verifier", try std.fmt.allocPrint(a, "{s}/in/zethro-verify", .{root}),
        "--out",      try std.fmt.allocPrint(a, "{s}/out", .{root}),
    });
    var dir = try tmp.dir.openDir(io, "out/repo/images/1.0.2", .{ .iterate = true });
    defer dir.close(io);
    var names: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(io)) |e| try names.append(a, try a.dupe(u8, e.name));
    std.mem.sort([]const u8, names.items, {}, struct {
        fn lt(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.order(u8, x, y) == .lt;
        }
    }.lt);
    return .{
        .names = names.items,
        .sums = try dir.readFileAlloc(io, "SHA256SUMS", a, .limited(1 << 16)),
    };
}

test "verifierName: the program carries the release's full version (D10.14, RL-05)" {
    var buf: [64]u8 = undefined;
    const got = try stage.verifierName(&buf, "1.0.2");
    try testing.expectEqualStrings("zethro-verify-1.0.2-amd64", got);
}

test "stage: images/<release>/ lists the verifier beside the images and the key (D10.14, RL-05)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const got = try staged(arena.allocator(), &tmp);
    const want = [_][]const u8{
        "SHA256SUMS",
        "zethro-archive-keyring.pgp",
        "zethro-os-1.0.2-desktop-amd64.iso",
        "zethro-os-1.0.2-server-amd64.iso",
        "zethro-verify-1.0.2-amd64",
    };
    try testing.expectEqual(want.len, got.names.len);
    for (want, got.names) |w, n| try testing.expectEqualStrings(w, n);
}

test "stage: SHA256SUMS holds the verifier with its digest, and only the three (D10.14, RL-05)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const got = try staged(arena.allocator(), &tmp);
    var d: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("binary\n", &d, .{});
    const fmt = "{x}  zethro-verify-1.0.2-amd64\n";
    const line = try std.fmt.allocPrint(arena.allocator(), fmt, .{&d});
    try testing.expect(std.mem.indexOf(u8, got.sums, line) != null);
    try testing.expectEqual(@as(usize, 3), std.mem.count(u8, got.sums, "\n"));
}

test "checkStagedVerifier: release-adopt refuses a verifier unlike the sums (D10.14, RL-12)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const a = arena.allocator();
    _ = try staged(a, &tmp);
    const out = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/out", .{tmp.sub_path});
    var text: std.Io.Writer.Allocating = .init(a);
    const c: stage.Ctx = .{
        .gpa = testing.allocator,
        .arena = a,
        .io = testing.io,
        .w = &text.writer,
    };
    try stage.checkStagedVerifier(c, out, "1.0.2");
    try tmp.dir.writeFile(testing.io, .{
        .sub_path = "out/repo/images/1.0.2/zethro-verify-1.0.2-amd64",
        .data = "changed\n",
    });
    try testing.expectError(error.VerifierChecksum, stage.checkStagedVerifier(c, out, "1.0.2"));
}
