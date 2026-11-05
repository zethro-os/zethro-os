// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The preseed of the custom partitioning entries (03-installer IN-18, H-40): the common preseed
//! without any answer of partman, so its menus, its confirmations and `Go Back` are the owner's.

const std = @import("std");

/// `common` without its `d-i partman...` lines; a comment stays.
pub fn withoutPartman(arena: std.mem.Allocator, common: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, common, '\n');
    while (it.next()) |line| {
        if (std.mem.startsWith(u8, line, "d-i partman")) continue;
        try out.appendSlice(arena, line);
        if (it.peek() != null) try out.append(arena, '\n');
    }
    return out.items;
}

test "withoutPartman: every answer of partman gone, the rest and the comments kept" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = "# Partitioning.\nd-i partman/confirm boolean true\n" ++
        "d-i partman-lvm/confirm boolean true\nd-i passwd/make-user boolean true\n";
    const kept = "# Partitioning.\nd-i passwd/make-user boolean true\n";
    try std.testing.expectEqualStrings(kept, try withoutPartman(a, text));
    const preseed = @embedFile("preseed_common");
    try std.testing.expect(std.mem.indexOf(u8, preseed, "\nd-i partman/confirm ") != null);
    const free = try withoutPartman(a, preseed);
    try std.testing.expect(std.mem.indexOf(u8, free, "\nd-i partman") == null);
}
