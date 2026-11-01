// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `runner.zig` (09-testing sec. 3), kept
//! apart so each file stays within STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const mod = @import("runner.zig");
const Tail = mod.Tail;
const limitSeconds = mod.limitSeconds;

const testing = std.testing;

test "tail keeps the last 40 lines in order" {
    var t: Tail = .{};
    var name: [8]u8 = undefined;
    for (0..45) |i| t.push(try std.fmt.bufPrint(&name, "l{d}", .{i}));
    var out: [1024]u8 = undefined;
    var w: Io.Writer = .fixed(&out);
    try t.write(&w);
    try testing.expect(std.mem.startsWith(u8, w.buffered(), "    l5\n    l6\n"));
    try testing.expect(std.mem.endsWith(u8, w.buffered(), "    l44\n"));
}

test "limitSeconds takes the shorter of the file's and the cell's limit" {
    try testing.expectEqual(@as(u32, 900), limitSeconds(3600, 900));
    try testing.expectEqual(@as(u32, 300), limitSeconds(300, 900));
    try testing.expectEqual(@as(u32, 3600), limitSeconds(3600, null));
}
