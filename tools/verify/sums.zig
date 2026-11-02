// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! zethro-verify: SHA256SUMS lines and the hash of a file.

const std = @import("std");
const Io = std.Io;
const base = @import("base.zig");

const CHUNK: usize = 1024 * 1024;

pub const SumEntry = struct { hex: []const u8, name: []const u8 };

pub fn parseSums(alloc: std.mem.Allocator, text: []const u8) ![]SumEntry {
    var list = std.ArrayList(SumEntry).empty;
    errdefer list.deinit(alloc);
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        const line = base.stripCR(raw);
        if (line.len < 66) continue;
        if (line[64] != ' ') continue;
        if (line[65] != ' ' and line[65] != '*') continue;
        try list.append(alloc, .{ .hex = line[0..64], .name = line[66..] });
    }
    return try list.toOwnedSlice(alloc);
}

// Streams a file through SHA-256; null when it does not exist.
pub fn hashFile(alloc: std.mem.Allocator, path: []const u8) !?[32]u8 {
    const f = Io.Dir.cwd().openFile(base.g_io, path, .{}) catch |e| switch (e) {
        error.FileNotFound => return null,
        else => return e,
    };
    defer f.close(base.g_io);
    var h = std.crypto.hash.sha2.Sha256.init(.{});
    const buf = try alloc.alloc(u8, CHUNK);
    defer alloc.free(buf);
    var rbuf: [64 * 1024]u8 = undefined;
    var r = f.reader(base.g_io, &rbuf);
    while (true) {
        const n = try r.interface.readSliceShort(buf);
        if (n == 0) break;
        h.update(buf[0..n]);
        if (n < buf.len) break;
    }
    var out: [32]u8 = undefined;
    h.final(&out);
    return out;
}

pub fn checkOne(
    alloc: std.mem.Allocator,
    out: *Io.Writer,
    e: SumEntry,
    mismatch: *bool,
    missing: *bool,
) void {
    const h = hashFile(alloc, e.name) catch {
        out.print("FAIL {s} read error\n", .{e.name}) catch {};
        mismatch.* = true;
        return;
    };
    const hv = h orelse {
        out.print("FAIL {s} not found\n", .{e.name}) catch {};
        missing.* = true;
        return;
    };
    const hex = std.fmt.bytesToHex(hv, .lower);
    if (!std.ascii.eqlIgnoreCase(&hex, e.hex)) {
        out.print("FAIL {s} sha256 mismatch\n", .{e.name}) catch {};
        mismatch.* = true;
    } else out.print("ok {s}\n", .{e.name}) catch {};
}

test "sums parser accepts both separators" {
    const t = "0000000000000000000000000000000000000000000000000000000000000000  a.iso\n" ++
        "1111111111111111111111111111111111111111111111111111111111111111 *b.iso\nnot a line\n";
    const e = try parseSums(std.testing.allocator, t);
    defer std.testing.allocator.free(e);
    try std.testing.expectEqual(@as(usize, 2), e.len);
    try std.testing.expectEqualStrings("a.iso", e[0].name);
    try std.testing.expectEqualStrings("b.iso", e[1].name);
}
