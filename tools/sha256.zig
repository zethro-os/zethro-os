// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! SHA-256 of files, for every check before use (SC-03, SC-07): the base image and the
//! built images (image builder, matrix runner) and the pool of 03-installer IN-07 (image
//! builder, `zethro-setup`). Split from `runner.zig` in D02.1, which needs it in three tools.

const std = @import("std");
const Io = std.Io;

/// The SHA-256 of `path` below `dir`, read in 1 MiB blocks.
pub fn file(gpa: std.mem.Allocator, io: Io, dir: Io.Dir, path: []const u8) ![32]u8 {
    const f = try dir.openFile(io, path, .{});
    defer f.close(io);
    const buf = try gpa.alloc(u8, 1 << 20);
    defer gpa.free(buf);
    var hash: std.crypto.hash.sha2.Sha256 = .init(.{});
    var offset: u64 = 0;
    while (true) {
        const n = try f.readPositional(io, &.{buf}, offset);
        if (n == 0) break;
        hash.update(buf[0..n]);
        offset += n;
    }
    var got: [32]u8 = undefined;
    hash.final(&got);
    return got;
}

/// True when the SHA-256 of `path` below `dir` equals `want`.
pub fn matches(gpa: std.mem.Allocator, io: Io, dir: Io.Dir, path: []const u8, want: [32]u8) !bool {
    const got = try file(gpa, io, dir, path);
    return std.mem.eql(u8, &got, &want);
}

const testing = std.testing;

test "file hashes a file; matches compares" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "f", .data = "abc" });
    const got = try file(testing.allocator, testing.io, tmp.dir, "f");
    var want: [32]u8 = undefined;
    _ = try std.fmt.hexToBytes(
        &want,
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    );
    try testing.expectEqualSlices(u8, &want, &got);
    try testing.expect(try matches(testing.allocator, testing.io, tmp.dir, "f", want));
    want[0] ^= 1;
    try testing.expect(!try matches(testing.allocator, testing.io, tmp.dir, "f", want));
}
