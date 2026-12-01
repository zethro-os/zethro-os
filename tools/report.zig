// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The nightly report of the full matrix (09-testing MX-15): each cell's result, the first
//! line of its runner's report, read back from `zig-out/matrix/<cell>.result`; the report
//! with the commit, the date, one row per cell in the matrix's order, and the totals.
//!
//! Invariants: a result's reason is the runner's text, which passed the line splitter
//! (SC-04); a cell without a result is a failure, never left out.

const std = @import("std");
const Io = std.Io;

pub const Result = struct { ok: bool, seconds: ?u64, reason: []const u8 };
pub const Row = struct { cell: []const u8, result: ?Result };

/// The runner's first line: `ok   <cell> <N>s`, `FAIL <cell>: <reason>` or `could not run ...`.
pub fn result(text: []const u8) error{BadResult}!Result {
    const first = std.mem.sliceTo(text, '\n');
    if (std.mem.startsWith(u8, first, "ok   ")) {
        const sp = std.mem.lastIndexOfScalar(u8, first, ' ') orelse return error.BadResult;
        const n = std.mem.trimEnd(u8, first[sp + 1 ..], "s");
        const secs = std.fmt.parseInt(u64, n, 10) catch return error.BadResult;
        return .{ .ok = true, .seconds = secs, .reason = "" };
    }
    if (std.mem.startsWith(u8, first, "FAIL ")) {
        const colon = std.mem.indexOf(u8, first, ": ") orelse return error.BadResult;
        return .{ .ok = false, .seconds = null, .reason = first[colon + 2 ..] };
    }
    if (std.mem.startsWith(u8, first, "could not run"))
        return .{ .ok = false, .seconds = null, .reason = first };
    return error.BadResult;
}

pub fn passed(rows: []const Row) bool {
    for (rows) |r| if (r.result == null or !r.result.?.ok) return false;
    return true;
}

/// `report.md`: the commit and the date, a table of the rows, the totals.
pub fn write(w: *Io.Writer, commit: []const u8, epoch: i64, rows: []const Row) !void {
    const es: std.time.epoch.EpochSeconds = .{ .secs = @intCast(epoch) };
    const yd = es.getEpochDay().calculateYearDay();
    const md = yd.calculateMonthDay();
    const ds = es.getDaySeconds();
    try w.print(
        "# Matrix report\n\nCommit `{s}`, {d}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}Z.\n\n",
        .{
            commit,                    yd.year,              md.month.numeric(),
            md.day_index + 1,          ds.getHoursIntoDay(), ds.getMinutesIntoHour(),
            ds.getSecondsIntoMinute(),
        },
    );
    try w.writeAll("| Result | Cell | Seconds | First failure |\n|---|---|---|---|\n");
    var ok: usize = 0;
    for (rows) |r| {
        const res = r.result orelse Result{ .ok = false, .seconds = null, .reason = "no result" };
        if (res.ok) ok += 1;
        try w.print("| {s} | `{s}` | ", .{ if (res.ok) "ok" else "FAIL", r.cell });
        if (res.seconds) |s| try w.print("{d}", .{s}) else try w.writeAll("-");
        if (res.reason.len == 0)
            try w.writeAll(" | |\n")
        else
            try w.print(" | {s} |\n", .{res.reason});
    }
    try w.print("\n{d} cells: {d} ok, {d} failed.\n", .{ rows.len, ok, rows.len - ok });
}

test {
    _ = @import("report_test.zig");
}
