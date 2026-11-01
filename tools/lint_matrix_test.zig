// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `lint_matrix.zig` (09-testing MX-01), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const lint = @import("lint.zig");
const lm = @import("lint_matrix.zig");
const cells = @import("cells.zig");

const testing = std.testing;

test "statedCount: the cells the paragraph of the full matrix states" {
    const doc = "Quick matrix for `check`: ... Full matrix nightly\n(MX-15): every fresh " ++
        "combination ... firmwares, 6 cells; 30 cells (decision of the project owner, D08.1).";
    try testing.expectEqual(@as(?usize, 30), lm.statedCount(doc));
    try testing.expectEqual(@as(?usize, null), lm.statedCount("no such paragraph"));
}

fn tree(tmp: *testing.TmpDir, count: []const u8, skip: ?[]const u8) !void {
    try tmp.dir.createDirPath(testing.io, "docs/spec");
    try tmp.dir.createDirPath(testing.io, "tests/matrix/parts");
    const doc_fmt = "Full matrix nightly: {s} cells (decision).\n";
    const doc = try std.fmt.allocPrint(testing.allocator, doc_fmt, .{count});
    defer testing.allocator.free(doc);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "docs/spec/09-testing.md", .data = doc });
    const part: std.Io.Dir.WriteFileOptions = .{
        .sub_path = "tests/matrix/parts/login.part",
        .data = "end login:\n",
    };
    try tmp.dir.writeFile(testing.io, part);
    var buf: [cells.max_name]u8 = undefined;
    for (cells.all) |c| {
        const name = c.name(&buf);
        if (skip) |s| if (std.mem.eql(u8, s, name)) continue;
        const path = try std.fmt.allocPrint(testing.allocator, "tests/matrix/{s}.expect", .{name});
        defer testing.allocator.free(path);
        const data = "timeout 60\ninclude login\n";
        try tmp.dir.writeFile(testing.io, .{ .sub_path = path, .data = data });
    }
}

fn findings(tmp: *testing.TmpDir) !usize {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var r: lint.Report = .{ .arena = arena.allocator() };
    try lm.check(testing.allocator, arena.allocator(), testing.io, tmp.dir, &r);
    return r.items.items.len;
}

test "check: the stated count, a file for every cell, every file a cell's, each parses" {
    var ok = testing.tmpDir(.{});
    defer ok.cleanup();
    try tree(&ok, "30", null);
    try testing.expectEqual(@as(usize, 0), try findings(&ok));
    var wrong = testing.tmpDir(.{});
    defer wrong.cleanup();
    try tree(&wrong, "36", null);
    try testing.expectEqual(@as(usize, 1), try findings(&wrong));
    var missing = testing.tmpDir(.{});
    defer missing.cleanup();
    try tree(&missing, "30", "bios-server-8g-plain-static-fresh");
    try testing.expectEqual(@as(usize, 1), try findings(&missing));
    var extra = testing.tmpDir(.{});
    defer extra.cleanup();
    try tree(&extra, "30", null);
    const stray = "tests/matrix/stock-uefi.expect";
    try extra.dir.writeFile(testing.io, .{ .sub_path = stray, .data = "timeout 60\n" });
    try testing.expectEqual(@as(usize, 1), try findings(&extra));
    var bad = testing.tmpDir(.{});
    defer bad.cleanup();
    try tree(&bad, "30", null);
    const one = "tests/matrix/bios-server-8g-plain-static-fresh.expect";
    try bad.dir.writeFile(testing.io, .{ .sub_path = one, .data = "include nowhere\n" });
    try testing.expectEqual(@as(usize, 1), try findings(&bad));
}
