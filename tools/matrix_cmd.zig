// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The matrix runner's commands besides one cell (09-testing MX-01, MX-15): `--list`, the
//! cells of the full matrix one per line, and `report --dir DIR --root DIR`, the nightly
//! report from the cells' result files, the commit from git, which fails when a cell failed.
//!
//! Invariants: only `<dir>/<cell>.result` files of the matrix's cells are read and only
//! `<dir>/report.md` is written (SC-11); the commit passes an allow-list (SC-01).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const cells = @import("cells.zig");
const report = @import("report.zig");

pub fn list(w: *Io.Writer) !void {
    var buf: [cells.max_name]u8 = undefined;
    for (cells.nightly) |c| try w.print("{s}\n", .{c.name(&buf)});
}

fn validCommit(s: []const u8) bool {
    if (s.len < 7 or s.len > 40) return false;
    for (s) |c| if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return false;
    return true;
}

/// The commit of `root`, from git when it runs, or `unknown`.
fn commitOf(io: Io, arena: std.mem.Allocator, root: []const u8) []const u8 {
    const res = std.process.run(arena, io, .{
        .argv = &.{ "git", "-C", root, "rev-parse", "--short=12", "HEAD" },
    }) catch return "unknown";
    const c = std.mem.trim(u8, res.stdout, " \n");
    return if (res.term.success() and validCommit(c)) c else "unknown";
}

/// MX-15: `<dir>/report.md`; 0 when every cell passed, 1 otherwise, 2 on bad arguments.
pub fn reportCommand(
    io: Io,
    arena: std.mem.Allocator,
    w: *Io.Writer,
    argv: []const []const u8,
) !u8 {
    const raw = args.pairs(enum { dir, root }, argv) catch return 2;
    const dir = args.path(raw.get(.dir) orelse return 2) catch return 2;
    const root = args.path(raw.get(.root) orelse return 2) catch return 2;
    const commit = commitOf(io, arena, root);
    var rows: [cells.nightly.len]report.Row = undefined;
    for (cells.nightly, 0..) |c, i| {
        var buf: [cells.max_name]u8 = undefined;
        const name = try arena.dupe(u8, c.name(&buf));
        const path = try std.fmt.allocPrint(arena, "{s}/{s}.result", .{ dir, name });
        const text = Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(1 << 16)) catch null;
        rows[i] = .{ .cell = name, .result = if (text) |t| report.result(t) catch null else null };
    }
    var out: Io.Writer.Allocating = .init(arena);
    const secs = @divFloor(Io.Clock.real.now(io).nanoseconds, std.time.ns_per_s);
    try report.write(&out.writer, commit, @intCast(secs), &rows);
    const md = try std.fmt.allocPrint(arena, "{s}/report.md", .{dir});
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = md, .data = out.written() });
    try w.writeAll(out.written());
    return if (report.passed(&rows)) 0 else 1;
}

test {
    _ = report;
    _ = cells;
}
