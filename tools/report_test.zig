// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `report.zig` (09-testing MX-15), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const report = @import("report.zig");

const testing = std.testing;

test "result: the runner's first line, ok with its seconds or FAIL with its reason" {
    const ok = try report.result("ok   uefi-server-2g-encrypted-dhcp-fresh 271s\nmore\n");
    try testing.expect(ok.ok);
    try testing.expectEqual(@as(u64, 271), ok.seconds.?);
    const bad = try report.result("FAIL bios-desktop-8g-plain-static-fresh: forbidden line\n");
    try testing.expect(!bad.ok);
    try testing.expectEqualStrings("forbidden line", bad.reason);
    const cannot = try report.result("could not run x: no image\n");
    try testing.expect(!cannot.ok);
    try testing.expectError(error.BadResult, report.result(""));
}

test "write: the commit, the date, one line per cell in the matrix's order, the totals" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const rows = [_]report.Row{
        .{
            .cell = "uefi-server-2g-encrypted-dhcp-fresh",
            .result = .{ .ok = true, .seconds = 271, .reason = "" },
        },
        .{
            .cell = "bios-desktop-8g-plain-static-fresh",
            .result = .{ .ok = false, .seconds = null, .reason = "time limit" },
        },
        .{ .cell = "uefi-desktop-8g-plain-static-previous", .result = null },
    };
    try report.write(&out.writer, "0123abc", 1793229651, &rows);
    const r = out.written();
    try testing.expect(std.mem.startsWith(u8, r, "# Matrix report\n"));
    try testing.expect(std.mem.indexOf(u8, r, "Commit `0123abc`, 2026-10-28T23:20:51Z.") != null);
    for ([_][]const u8{
        "| ok | `uefi-server-2g-encrypted-dhcp-fresh` | 271 | |\n",
        "| FAIL | `bios-desktop-8g-plain-static-fresh` | - | time limit |\n",
        "| FAIL | `uefi-desktop-8g-plain-static-previous` | - | no result |\n",
    }) |row| try testing.expect(std.mem.indexOf(u8, r, row) != null);
    try testing.expect(std.mem.endsWith(u8, r, "\n3 cells: 1 ok, 2 failed.\n"));
    try testing.expect(!report.passed(&rows));
    try testing.expect(report.passed(rows[0..1]));
}
