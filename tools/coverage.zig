// SPDX-License-Identifier: BSD-2-Clause
//! The coverage rule of 09-testing sec. 5, part of the lint: every requirement marked T in
//! the Chk column of `docs/REQUIREMENTS.md` up to the current release has an entry in the
//! doctor's table (`tools/doctor/table.zig`); the current release is the highest release of
//! an increment in the plan's status table that is not `planned`.

const std = @import("std");
const table = @import("doctor/table.zig");

/// A requirement of the specification: its ID, release and check marks.
pub const Requirement = struct { id: []const u8, release: []const u8, chk: []const u8 };

/// The requirement rows of `text`; slices borrow from it.
pub fn requirements(arena: std.mem.Allocator, text: []const u8) ![]const Requirement {
    _ = arena;
    _ = text;
    return error.NotImplemented;
}

/// The current release of the plan's status table, e.g. `0.2`, or null when every increment
/// is planned.
pub fn currentRelease(plan: []const u8) ?[]const u8 {
    _ = plan;
    return null;
}

/// True when release `a` is at or below release `b` (`MAJOR.MINOR`).
pub fn atOrBelow(a: []const u8, b: []const u8) bool {
    _ = a;
    _ = b;
    return false;
}

/// The IDs of requirements marked T up to `release` that `entries` lacks.
pub fn missing(
    arena: std.mem.Allocator,
    reqs: []const Requirement,
    release: []const u8,
    entries: []const table.Entry,
) ![]const []const u8 {
    _ = arena;
    _ = reqs;
    _ = release;
    _ = entries;
    return error.NotImplemented;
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
