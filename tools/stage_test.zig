// SPDX-License-Identifier: BSD-2-Clause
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

test "fingerprint: the one secret key of gpg's colon listing (RL-06)" {
    const one =
        \\sec:u:255:22:0123456789ABCDEF:1761700000:::u:::scESC:::+:::ed25519:::0:
        \\fpr:::::::::0123456789ABCDEF0123456789ABCDEF01234567:
        \\grp:::::::::00112233445566778899AABBCCDDEEFF00112233:
        \\uid:u::::1761700000::HASH::Zethro OS test key::::::::::0:
        \\
    ;
    try testing.expectEqualStrings(
        "0123456789ABCDEF0123456789ABCDEF01234567",
        try stage.fingerprint(one),
    );
    try testing.expectError(error.NoKey, stage.fingerprint(""));
    const two = one ++ one;
    try testing.expectError(error.SeveralKeys, stage.fingerprint(two));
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
