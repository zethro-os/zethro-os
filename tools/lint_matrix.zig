// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The lint of the QEMU matrix (09-testing MX-01): the cell count 09 sec. 2 states equals the
//! cells of `cells.zig`; every cell has its expectation file under `tests/matrix/` and every
//! file there is a cell's; each file parses, its parts included (sec. 3).
//!
//! Invariants: reads only under the root (SC-11); findings name files and counts only.

const std = @import("std");
const Io = std.Io;
const lint = @import("lint.zig");
const cells = @import("cells.zig");
const expect = @import("expect.zig");

const doc = "docs/spec/09-testing.md";
const dir = "tests/matrix";

/// The number before ` cells (` in the paragraph of the full matrix, or null.
pub fn statedCount(text: []const u8) ?usize {
    const start = std.mem.indexOf(u8, text, "Full matrix nightly") orelse return null;
    const at = std.mem.indexOfPos(u8, text, start, " cells (") orelse return null;
    var i = at;
    while (i > start and std.ascii.isDigit(text[i - 1])) i -= 1;
    return std.fmt.parseInt(usize, text[i..at], 10) catch null;
}

/// The cells' names, each once (`cells.all`).
fn names(arena: std.mem.Allocator) !std.StringHashMapUnmanaged(void) {
    var out: std.StringHashMapUnmanaged(void) = .empty;
    for (cells.all) |c| {
        var buf: [cells.max_name]u8 = undefined;
        try out.put(arena, try arena.dupe(u8, c.name(&buf)), {});
    }
    return out;
}

pub fn check(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    r: *lint.Report,
) !void {
    const text = root.readFileAlloc(io, doc, arena, .limited(1 << 22)) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
    if (statedCount(text) != cells.full.len)
        try r.add(doc, 1, "MX-01", "the stated cell count is not {d}, the cells of cells.zig", .{
            cells.full.len,
        });
    var matrix = root.openDir(io, dir, .{ .iterate = true }) catch |err| switch (err) {
        error.FileNotFound => return r.add(dir, 1, "MX-01", "no expectation files", .{}),
        else => return err,
    };
    defer matrix.close(io);
    var want = try names(arena);
    var it = matrix.iterate();
    while (try it.next(io)) |e| {
        if (e.kind != .file or !std.mem.endsWith(u8, e.name, ".expect")) continue;
        const path = try std.fmt.allocPrint(arena, "{s}/{s}", .{ dir, e.name });
        const name = e.name[0 .. e.name.len - ".expect".len];
        if (!want.remove(name)) {
            try r.add(path, 1, "MX-01", "an expectation file of no cell", .{});
            continue;
        }
        try checkExpect(gpa, arena, io, matrix, r, path, e.name);
    }
    var left = want.keyIterator();
    while (left.next()) |n| try r.add(dir, 1, "MX-01", "cell {s} has no expectation file", .{n.*});
}

/// The file `name` of `matrix` parses, its parts included.
fn checkExpect(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    matrix: Io.Dir,
    r: *lint.Report,
    path: []const u8,
    name: []const u8,
) !void {
    const raw = try matrix.readFileAlloc(io, name, arena, .limited(expect.max_file_bytes + 1));
    const text = expect.expand(arena, io, matrix, raw) catch |err|
        return r.add(path, 1, "R-PIPE-03", "expectation file: include: {t}", .{err});
    var line_no: usize = 0;
    const spec = expect.parse(gpa, text, &line_no) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => return r.add(path, line_no, "R-PIPE-03", "expectation file: {t}", .{err}),
    };
    spec.deinit(gpa);
}

test {
    _ = @import("lint_matrix_test.zig");
}
