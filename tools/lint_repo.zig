// SPDX-License-Identifier: BSD-2-Clause
//! Repository walk of the lint (`lint.zig`): lists the files under the root, collects the
//! rule and requirement IDs the documents define, runs the checks of each file's kind and
//! the edition check of PL-02, and writes the report.
//!
//! Invariants: the lint reads only under the root and writes nothing but its report
//! (SC-11); report text from files is escaped (SC-04).

const std = @import("std");
const Io = std.Io;
const lint = @import("lint.zig");
const pkglist = @import("pkglist.zig");
const expect = @import("expect.zig");
const base = @import("base.zig");

pub const Shellcheck = enum { unknown, present, absent };

/// Lints every file under `root` and writes one line per finding to `w`. Returns 0 when
/// clean, 1 on any finding.
pub fn run(gpa: std.mem.Allocator, arena: std.mem.Allocator, io: Io, root: Io.Dir, w: *Io.Writer) !u8 {
    _ = gpa;
    _ = arena;
    _ = io;
    _ = root;
    _ = w;
    return 2;
}

/// PL-01 and PK-01 on one list: it parses, every citation is an ID some document defines,
/// and only `desktop.list` includes `server.list`.
pub fn checkList(
    gpa: std.mem.Allocator,
    r: *lint.Report,
    ids: *const std.StringHashMapUnmanaged(void),
    path: []const u8,
    text: []const u8,
) !void {
    _ = gpa;
    _ = r;
    _ = ids;
    _ = path;
    _ = text;
}

const testing = std.testing;

fn rules(r: *const lint.Report, arena: std.mem.Allocator) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (r.items.items) |i| try out.print(arena, "{s}:{d} ", .{ i.rule, i.line });
    return out.items;
}

test "checkList: citations must be defined, only desktop.list includes" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var r: lint.Report = .{ .arena = arena.allocator() };
    var ids: std.StringHashMapUnmanaged(void) = .empty;
    try ids.put(arena.allocator(), "R-NET-02", {});
    const sp = "# SPDX-License-Identifier: BSD-2-Clause\n";
    try checkList(testing.allocator, &r, &ids, "conf/packages/server.list", sp ++ "curl  # R-NET-02\nwget  # R-NET-99\n");
    try checkList(testing.allocator, &r, &ids, "conf/packages/server.list", sp ++ "include server.list\n");
    try checkList(testing.allocator, &r, &ids, "conf/packages/desktop.list", sp ++ "curl  # R-NET-02\n");
    try checkList(testing.allocator, &r, &ids, "conf/packages/desktop.list", sp ++ "include server.list\n");
    try checkList(testing.allocator, &r, &ids, "conf/packages/x.list", sp ++ "curl\n");
    try testing.expectEqualStrings("PK-01:3 PL-02:1 PL-02:1 PL-01:2 ", try rules(&r, arena.allocator()));
}

test "run: a clean tree, then one finding per bad file" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var tmp = testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const io = testing.io;
    try tmp.dir.createDirPath(io, "docs");
    try tmp.dir.createDirPath(io, "conf/packages");
    try tmp.dir.writeFile(io, .{ .sub_path = "docs/R.md", .data = "| R-NET-02 | Tools. |\n| SS-06 | Server. |\n" });
    const sp = "# SPDX-License-Identifier: BSD-2-Clause\n";
    try tmp.dir.writeFile(io, .{ .sub_path = "conf/packages/server.list", .data = sp ++ "curl  # R-NET-02\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "conf/packages/server-only.list", .data = sp ++ "fail2ban  # SS-06\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "conf/packages/desktop.list", .data = sp ++ "include server.list\n" });
    var out: [4096]u8 = undefined;
    var w: Io.Writer = .fixed(&out);
    try testing.expectEqual(@as(u8, 0), try run(testing.allocator, arena.allocator(), io, tmp.dir, &w));
    try tmp.dir.writeFile(io, .{ .sub_path = "conf/packages/desktop.list", .data = sp ++ "include server.list\ncurl  # R-NET-02\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Makefile", .data = "all:\n" });
    try tmp.dir.createDirPath(io, ".git");
    try tmp.dir.writeFile(io, .{ .sub_path = ".git/HEAD", .data = "ignored\n" });
    w = .fixed(&out);
    try testing.expectEqual(@as(u8, 1), try run(testing.allocator, arena.allocator(), io, tmp.dir, &w));
    try testing.expect(std.mem.indexOf(u8, w.buffered(), "Makefile:1: LG-04:") != null);
    try testing.expect(std.mem.indexOf(u8, w.buffered(), "curl is listed twice in the desktop edition") != null);
    try testing.expect(std.mem.indexOf(u8, w.buffered(), ".git") == null);
}
