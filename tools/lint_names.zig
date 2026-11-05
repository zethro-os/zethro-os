// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! CS-02: the private names, in every file kind the lint scans, in any letter case and as whole
//! words, so that a word holding one as its letters passes. The copyright holder's name in
//! `NOTICE` and the copyright lines is not a private name (docs/PROCESS.md rule 15).

const std = @import("std");
const lint = @import("lint.zig");

/// The hosts of docs/PROCESS.md sec. 4 and their account's home; a guest path is not one.
const private_names = [_][]const u8{ "/ho" ++ "me/zethro", "Or" ++ "bi", "Fu" ++ "ry" };

pub fn check(r: *lint.Report, path: []const u8, text: []const u8) !void {
    var it = std.mem.splitScalar(u8, text, '\n');
    var n: usize = 0;
    while (it.next()) |line| {
        n += 1;
        for (private_names) |name| if (hasWord(line, name))
            try r.add(path, n, "CS-02", "contains the private name {s}", .{name});
    }
}

fn hasWord(line: []const u8, word: []const u8) bool {
    if (line.len < word.len) return false;
    for (0..line.len - word.len + 1) |at| {
        if (!std.ascii.eqlIgnoreCase(line[at..][0..word.len], word)) continue;
        const end = at + word.len;
        const open = at == 0 or !std.ascii.isAlphanumeric(line[at - 1]);
        if (open and (end == line.len or !std.ascii.isAlphanumeric(line[end]))) return true;
    }
    return false;
}

test "hasWord: any letter case, a whole word only" {
    const name = private_names[1];
    const upper = "OR" ++ "BI";
    const lower = "or" ++ "bi";
    try std.testing.expect(hasWord("a " ++ name ++ " b", name));
    try std.testing.expect(hasWord("a " ++ upper ++ " b", name));
    try std.testing.expect(hasWord("key@" ++ lower, name));
    try std.testing.expect(!hasWord("f" ++ lower ++ "ds", name));
    try std.testing.expect(!hasWord(lower ++ "t", name));
    try std.testing.expect(!hasWord("f" ++ lower ++ "d " ++ lower ++ "t", name));
}

test "check: one finding per line and name, in any file kind's text" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var r: lint.Report = .{ .arena = arena.allocator() };
    try check(&r, "a.md", "clean\nhost " ++ "fu" ++ "ry\n");
    try std.testing.expectEqual(@as(usize, 1), r.items.items.len);
}
