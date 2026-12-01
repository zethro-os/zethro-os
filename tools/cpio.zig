// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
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
    var offset: usize = 0;
    for (entries, 1..) |e, ino| {
        if (!validPath(e.path)) return error.BadPath;
        const mode: u32 = if (e.data == null) 0o040755 else 0o100644;
        const nlink: u32 = if (e.data == null) 2 else 1;
        const size = if (e.data) |d| d.len else 0;
        try header(w, &offset, @intCast(ino), mode, nlink, size, e.path);
        if (e.data) |d| {
            try w.writeAll(d);
            offset += d.len;
            try pad(w, &offset);
        }
    }
    try header(w, &offset, 0, 0, 1, 0, "TRAILER!!!");
}

/// One header, the name with its NUL, and the padding after them.
fn header(
    w: *Io.Writer,
    offset: *usize,
    ino: u32,
    mode: u32,
    nlink: u32,
    size: usize,
    name: []const u8,
) Error!void {
    // ino, mode, uid, gid, nlink, mtime, filesize, devmajor, devminor, rdevmajor,
    // rdevminor, namesize, check.
    const fields = [13]u32{
        ino, mode, 0, 0, nlink, 0, @intCast(size), 0, 0, 0, 0, @intCast(name.len + 1), 0,
    };
    try w.writeAll("070701");
    for (fields) |f| try w.print("{X:0>8}", .{f});
    try w.writeAll(name);
    try w.writeByte(0);
    offset.* += 110 + name.len + 1;
    try pad(w, offset);
}

fn pad(w: *Io.Writer, offset: *usize) Error!void {
    while (offset.* % 4 != 0) : (offset.* += 1) try w.writeByte(0);
}

/// Relative, components of `[A-Za-z0-9._+-]` other than `.` and `..`, at most 255 bytes.
fn validPath(p: []const u8) bool {
    if (p.len == 0 or p.len > 255) return false;
    var it = std.mem.splitScalar(u8, p, '/');
    while (it.next()) |c| {
        if (c.len == 0 or std.mem.eql(u8, c, ".") or std.mem.eql(u8, c, "..")) return false;
        for (c) |ch| {
            const other = std.mem.indexOfScalar(u8, "._+-", ch) == null;
            if (!std.ascii.isAlphanumeric(ch) and other) return false;
        }
    }
    return true;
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
