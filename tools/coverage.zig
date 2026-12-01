// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The coverage rule of 09-testing sec. 5, part of the lint: every requirement marked T in
//! the Chk column of `docs/REQUIREMENTS.md` up to the current release has an entry in the
//! doctor's table (`tools/doctor/table.zig`); the current release is the highest release of
//! an increment in the plan's status table that is not `planned`.

const std = @import("std");
const Io = std.Io;
const table = @import("doctor/table.zig");

/// The IDs the doctor's table lacks, read from the documents under `root`; none when the
/// documents are absent, as in the lint's own test trees.
pub fn inRepository(arena: std.mem.Allocator, io: Io, root: Io.Dir) ![]const []const u8 {
    const limit: Io.Limit = .limited(4 << 20);
    const reqs = root.readFileAlloc(io, "docs/REQUIREMENTS.md", arena, limit) catch |err|
        return if (err == error.FileNotFound) &.{} else err;
    const plan = try root.readFileAlloc(io, "docs/execution_plan.md", arena, limit);
    const release = currentRelease(plan) orelse return &.{};
    return missing(arena, try requirements(arena, reqs), release, &table.entries);
}

/// A requirement of the specification: its ID, release and check marks.
pub const Requirement = struct { id: []const u8, release: []const u8, chk: []const u8 };

/// The requirement rows of `text`; slices borrow from it.
pub fn requirements(arena: std.mem.Allocator, text: []const u8) ![]const Requirement {
    var out: std.ArrayList(Requirement) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const c = try cells(arena, line);
        // A requirement row: ID, text, Pri, Rel, Src, Chk, St.
        if (c.len != 7 or !std.mem.startsWith(u8, c[0], "R-")) continue;
        try out.append(arena, .{ .id = c[0], .release = c[3], .chk = c[5] });
    }
    return out.items;
}

/// The trimmed cells of a Markdown table row, or none for any other line.
fn cells(arena: std.mem.Allocator, line: []const u8) ![]const []const u8 {
    if (line.len < 2 or line[0] != '|' or line[line.len - 1] != '|') return &.{};
    var out: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, line[1 .. line.len - 1], '|');
    while (it.next()) |cell| try out.append(arena, std.mem.trim(u8, cell, " "));
    return out.items;
}

/// The current release of the plan's status table, e.g. `0.2`, or null when every increment
/// is planned.
pub fn currentRelease(plan: []const u8) ?[]const u8 {
    var best: ?[]const u8 = null;
    var lines = std.mem.splitScalar(u8, plan, '\n');
    while (lines.next()) |line| {
        // A status row: | Dnn.m | release | title | size | `state` |
        if (!std.mem.startsWith(u8, line, "| D") or !std.mem.endsWith(u8, line, "` |")) continue;
        var it = std.mem.splitScalar(u8, line[1 .. line.len - 1], '|');
        _ = it.next();
        const release = std.mem.trim(u8, it.next() orelse continue, " ");
        var state: []const u8 = "";
        while (it.next()) |cell| state = std.mem.trim(u8, cell, " `");
        if (std.mem.eql(u8, state, "planned") or parse(release) == null) continue;
        if (best == null or !atOrBelow(release, best.?)) best = release;
    }
    return best;
}

/// `MAJOR.MINOR` as two numbers, or null.
fn parse(s: []const u8) ?[2]u32 {
    const dot = std.mem.indexOfScalar(u8, s, '.') orelse return null;
    const major = std.fmt.parseUnsigned(u32, s[0..dot], 10) catch return null;
    const minor = std.fmt.parseUnsigned(u32, s[dot + 1 ..], 10) catch return null;
    return .{ major, minor };
}

/// True when release `a` is at or below release `b` (`MAJOR.MINOR`).
pub fn atOrBelow(a: []const u8, b: []const u8) bool {
    const x = parse(a) orelse return false;
    const y = parse(b) orelse return false;
    return x[0] < y[0] or (x[0] == y[0] and x[1] <= y[1]);
}

/// The IDs of requirements marked T up to `release` that `entries` lacks.
pub fn missing(
    arena: std.mem.Allocator,
    reqs: []const Requirement,
    release: []const u8,
    entries: []const table.Entry,
) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    outer: for (reqs) |r| {
        if (!atOrBelow(r.release, release) or !markedT(r.chk)) continue;
        for (entries) |e| if (std.mem.eql(u8, e.id, r.id)) continue :outer;
        try out.append(arena, r.id);
    }
    return out.items;
}

/// True when the Chk cell holds the mark T among its comma-separated marks.
fn markedT(chk: []const u8) bool {
    var it = std.mem.splitScalar(u8, chk, ',');
    while (it.next()) |m| if (std.mem.eql(u8, std.mem.trim(u8, m, " "), "T")) return true;
    return false;
}

const testing = std.testing;

const req_text =
    \\| ID | Requirement | Pri | Rel | Src | Chk | St |
    \\|---|---|---|---|---|---|---|
    \\| R-NET-02 | Tools present. | M | 0.2 | S-05 | T | O |
    \\| R-SEC-06 | Lynis. | M | 0.5 | S-08 | A | O |
    \\| R-BASE-02 | Locked list. | M | 0.1 | S-01 | U, T | P |
    \\| R-RT-02 | Kernels. | S | 2.0 | S-10 | T, H | O |
    \\| D-07 | A decision, not a requirement. | x | S-08 |
    \\
;

const plan_text =
    \\| Increment | Release | Title | Size | State |
    \\|---|---|---|---|---|
    \\| D01.1 | 0.1 | Repository | M | `accepted` |
    \\| D02.2 | 0.2 | Shell | M | `in progress` |
    \\| D03.1 | 0.3 | Desktop | M | `planned` |
    \\| D20.x | 2.0 | Live | - | `planned` |
    \\
;

test "requirements: ID, release and marks of each requirement row" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const r = try requirements(a.allocator(), req_text);
    try testing.expectEqual(@as(usize, 4), r.len);
    try testing.expectEqualStrings("R-BASE-02", r[2].id);
    try testing.expectEqualStrings("0.1", r[2].release);
    try testing.expectEqualStrings("U, T", r[2].chk);
}

test "currentRelease: the highest release not planned" {
    try testing.expectEqualStrings("0.2", currentRelease(plan_text).?);
    try testing.expect(currentRelease("| D01.1 | 0.1 | R | M | `planned` |\n") == null);
}

test "atOrBelow compares MAJOR.MINOR as numbers" {
    try testing.expect(atOrBelow("0.2", "0.2"));
    try testing.expect(atOrBelow("0.9", "0.10"));
    try testing.expect(!atOrBelow("1.0", "0.9"));
    try testing.expect(!atOrBelow("2.0", "0.2"));
}

test "missing: T requirements up to the release without an entry" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const r = try requirements(a.allocator(), req_text);
    const entries = [_]table.Entry{.{ .id = "R-BASE-02", .kind = .build, .note = "lists" }};
    const m = try missing(a.allocator(), r, "0.2", &entries);
    try testing.expectEqual(@as(usize, 1), m.len);
    try testing.expectEqualStrings("R-NET-02", m[0]);
}
