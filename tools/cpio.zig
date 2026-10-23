// SPDX-License-Identifier: BSD-2-Clause
//! The cpio archive of 03-installer IN-12, in the `newc` format the kernel unpacks as an
//! initramfs (Linux, `Documentation/driver-api/early-userspace/buffer-format.rst`): one
//! 110-byte ASCII header per entry, the name, the data, each padded to four bytes, and the
//! `TRAILER!!!` entry last. Uncompressed: the kernel takes it as it is.
//!
//! Invariants: the same entries give the same bytes (owner root, time 0, inode numbers in
//! entry order); names are relative, without `..`, of `[A-Za-z0-9/._+-]` (SC-02).

const std = @import("std");
const Io = std.Io;

pub const Entry = struct {
    /// Relative path inside the archive.
    path: []const u8,
    /// The file's bytes; null for a directory.
    data: ?[]const u8,
};

pub const Error = error{BadPath} || Io.Writer.Error;

/// Writes `entries` in the order given, then the trailer.
pub fn write(w: *Io.Writer, entries: []const Entry) Error!void {
    _ = w;
    _ = entries;
}

const testing = std.testing;

test "newc: a directory, a file and the trailer, byte for byte" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try write(&out.writer, &.{
        .{ .path = "usr", .data = null },
        .{ .path = "usr/a", .data = "hi" },
    });
    const want = "070701" ++ "00000001" ++ "000041ED" ++ "00000000" ++ "00000000" ++
        "00000002" ++ "00000000" ++ "00000000" ++ "00000000" ++ "00000000" ++ "00000000" ++
        "00000000" ++ "00000004" ++ "00000000" ++ "usr\x00" ++ "\x00\x00" ++
        "070701" ++ "00000002" ++ "000081A4" ++ "00000000" ++ "00000000" ++
        "00000001" ++ "00000000" ++ "00000002" ++ "00000000" ++ "00000000" ++ "00000000" ++
        "00000000" ++ "00000006" ++ "00000000" ++ "usr/a\x00" ++ "hi\x00\x00" ++
        "070701" ++ "00000000" ++ "00000000" ++ "00000000" ++ "00000000" ++
        "00000001" ++ "00000000" ++ "00000000" ++ "00000000" ++ "00000000" ++ "00000000" ++
        "00000000" ++ "0000000B" ++ "00000000" ++ "TRAILER!!!\x00" ++ "\x00\x00\x00";
    try testing.expectEqualStrings(want, out.written());
    try testing.expectEqual(@as(usize, 0), out.written().len % 4);
}

test "newc refuses names that leave the archive or carry odd bytes" {
    for ([_][]const u8{ "", "/etc/passwd", "../x", "a/../../x", "a b", "a\nb", "a//b" }) |p| {
        var out: Io.Writer.Allocating = .init(testing.allocator);
        defer out.deinit();
        try testing.expectError(error.BadPath, write(&out.writer, &.{.{ .path = p, .data = "" }}));
    }
}
