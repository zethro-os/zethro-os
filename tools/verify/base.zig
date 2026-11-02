// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! zethro-verify: the exit codes, the process-wide Io and the file reader.

const std = @import("std");
const Io = std.Io;

pub const MAX_INPUT: usize = 64 * 1024 * 1024;

pub const ExitCode = enum(u8) {
    ok = 0,
    sig_invalid = 1,
    sum_mismatch = 2,
    fp_mismatch = 3,
    malformed = 4,
    not_found = 5,
};
var stderr_buf: [4096]u8 = undefined;
// The Io instance is process-wide; kept here so the exit helpers can flush.
pub var g_io: Io = undefined;

pub fn errExit(code: ExitCode, comptime fmt: []const u8, args: anytype) noreturn {
    var w = Io.File.stderr().writer(g_io, &stderr_buf);
    w.interface.print("error: " ++ fmt ++ "\n", args) catch {};
    w.interface.flush() catch {};
    std.process.exit(@backingInt(code));
}

pub fn exitWith(out: *Io.Writer, code: ExitCode) noreturn {
    out.flush() catch {};
    std.process.exit(@backingInt(code));
}

// Reads a whole file or exits; it never returns an error.
pub fn readFile(alloc: std.mem.Allocator, path: []const u8) []u8 {
    const f = Io.Dir.cwd().openFile(g_io, path, .{}) catch |e|
        errExit(.not_found, "open {s}: {t}", .{ path, e });
    defer f.close(g_io);
    var rbuf: [64 * 1024]u8 = undefined;
    var r = f.reader(g_io, &rbuf);
    return r.interface.allocRemaining(alloc, .limited(MAX_INPUT)) catch |e|
        errExit(.malformed, "read {s}: {t}", .{ path, e });
}

pub fn stripCR(l: []const u8) []const u8 {
    if (l.len > 0 and l[l.len - 1] == '\r') return l[0 .. l.len - 1];
    return l;
}
