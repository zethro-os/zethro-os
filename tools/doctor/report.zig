// SPDX-License-Identifier: BSD-2-Clause
//! The lines of a doctor run (09-testing sec. 5): one per check result, `ok  R-NET-02
//! ifconfig present` or `FAIL R-SEC-05 unexpected listener 0.0.0.0:111`; `warn` for what
//! needs a person (SS-02), `skip` for what this machine cannot measure.
//!
//! Invariants: every text that came from the system is shown with control bytes escaped
//! (SC-04); lines keep their order.

const std = @import("std");
const Io = std.Io;

pub const Status = enum { ok, fail, warn, skip };

pub const Line = struct { status: Status, id: []const u8, text: []const u8 };

pub const Report = struct {
    arena: std.mem.Allocator,
    lines: std.ArrayList(Line) = .empty,

    pub fn add(
        r: *Report,
        status: Status,
        id: []const u8,
        comptime fmt: []const u8,
        args: anytype,
    ) !void {
        _ = r;
        _ = status;
        _ = id;
        _ = fmt;
        _ = args;
        return error.NotImplemented;
    }

    /// The number of lines with `status`.
    pub fn count(r: *const Report, status: Status) usize {
        _ = r;
        _ = status;
        return 0;
    }

    /// The lines, then `zethro-doctor: N ok, N failing, N warnings, N skipped`; never the word
    /// the matrix forbids (09-testing sec. 3).
    pub fn write(r: *const Report, w: *Io.Writer) Io.Writer.Error!void {
        _ = r;
        _ = w;
    }

    /// 1 on any failure, 2 on warnings only, else 0 (09-testing sec. 5).
    pub fn exitStatus(r: *const Report) u8 {
        _ = r;
        return 3;
    }
};

const testing = std.testing;

test "lines, escapes, summary and exit status" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    var r: Report = .{ .arena = a.allocator() };
    try r.add(.ok, "R-NET-02", "{s} present", .{"ifconfig"});
    try r.add(.fail, "R-SEC-05", "unexpected listener {s}", .{"0.0.0.0:111\x1b"});
    try r.add(.skip, "R-TOOL-01", "start time not measured", .{});
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try r.write(&out.writer);
    try testing.expectEqualStrings(
        "ok   R-NET-02 ifconfig present\n" ++
            "FAIL R-SEC-05 unexpected listener 0.0.0.0:111\\x1b\n" ++
            "skip R-TOOL-01 start time not measured\n" ++
            "zethro-doctor: 1 ok, 1 failing, 0 warnings, 1 skipped\n",
        out.written(),
    );
    try testing.expectEqual(@as(u8, 1), r.exitStatus());
    var w: Report = .{ .arena = a.allocator() };
    try w.add(.warn, "R-NET-04", "password login on", .{});
    try testing.expectEqual(@as(u8, 2), w.exitStatus());
    const clean: Report = .{ .arena = a.allocator() };
    try testing.expectEqual(@as(u8, 0), clean.exitStatus());
}
