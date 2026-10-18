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
const coverage = @import("coverage.zig");
const expect = @import("expect.zig");
const base = @import("base.zig");

pub const Shellcheck = enum { unknown, present, absent };

const skipped_dirs = [_][]const u8{ ".git", ".zig-cache", "zig-out" };
const max_file = 16 * 1024 * 1024;

/// Lints every file under `root` and writes one line per finding to `w`. Returns 0 when
/// clean, 1 on any finding.
pub fn run(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    w: *Io.Writer,
) !u8 {
    var r: lint.Report = .{ .arena = arena };
    const paths = try listFiles(arena, io, root, &r);
    var ids: std.StringHashMapUnmanaged(void) = .empty;
    for (paths) |p| {
        if (!std.mem.startsWith(u8, p, "docs/") or !std.mem.endsWith(u8, p, ".md")) continue;
        try collectIds(arena, &ids, try root.readFileAlloc(io, p, arena, .limited(max_file)));
    }
    var shellcheck: Shellcheck = .unknown;
    for (paths) |p| try checkFile(gpa, arena, io, root, &r, &ids, p, &shellcheck);
    try checkEditions(gpa, arena, io, root, &r);
    for (try coverage.inRepository(arena, io, root)) |id|
        try r.add("tools/doctor/table.zig", 1, "R-BASE-06", "{s} has no doctor entry", .{id});
    for (r.items.items) |f| try w.print("{f}:{d}: {s}: {f}\n", .{
        std.ascii.hexEscape(f.path, .upper), f.line, f.rule, std.ascii.hexEscape(f.msg, .upper),
    });
    if (shellcheck == .absent)
        try w.writeAll("not run: shellcheck is not installed; shell scripts unchecked (LG-02)\n");
    try w.print("lint: {d} files, {d} findings\n", .{ paths.len, r.items.items.len });
    return if (r.items.items.len == 0) 0 else 1;
}

/// Paths of regular files under `root`, sorted; build output and `.git` are skipped. Any
/// other kind of entry, a symbolic link included, is a finding: the lint follows nothing.
fn listFiles(arena: std.mem.Allocator, io: Io, root: Io.Dir, r: *lint.Report) ![]const []const u8 {
    var walker = try root.walkSelectively(arena);
    defer walker.deinit();
    var paths: std.ArrayList([]const u8) = .empty;
    while (try walker.next(io)) |entry| {
        const path = try arena.dupe(u8, entry.path);
        switch (entry.kind) {
            .file => try paths.append(arena, path),
            .directory => for (skipped_dirs) |d| {
                if (std.mem.eql(u8, path, d)) break;
            } else try walker.enter(io, entry),
            else => try r.add(path, 0, "LG-04", "not a regular file", .{}),
        }
    }
    std.mem.sort([]const u8, paths.items, {}, struct {
        fn less(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.less);
    return paths.items;
}

fn checkFile(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    r: *lint.Report,
    ids: *const std.StringHashMapUnmanaged(void),
    path: []const u8,
    shellcheck: *Shellcheck,
) !void {
    const kind = lint.classify(path);
    switch (kind) {
        .binary => return,
        .forbidden => return r.add(path, 1, "LG-04", "file kind or language not allowed", .{}),
        else => {},
    }
    const text = try root.readFileAllocOptions(io, path, arena, .limited(max_file), .of(u8), 0);
    try lint.checkText(r, path, kind, text);
    switch (kind) {
        .zig => try lint.checkZig(r, gpa, path, text),
        .list => try checkList(gpa, r, ids, path, text),
        .expect => try checkExpect(gpa, r, path, text),
        .zon => try checkZon(gpa, arena, r, path, text),
        .shell => try checkShell(gpa, io, root, r, path, text, shellcheck),
        else => {},
    }
    switch (kind) {
        .zon, .list, .expect, .shell, .config => try lint.checkPatterns(
            r,
            path,
            text,
            &lint.private_names,
            "CS-02",
        ),
        else => {},
    }
}

/// PL-01 and PK-01 on one list: it parses, every citation is an ID some document defines,
/// the group's rule comes first, and only `desktop.list` includes `server.list`.
pub fn checkList(
    gpa: std.mem.Allocator,
    r: *lint.Report,
    ids: *const std.StringHashMapUnmanaged(void),
    path: []const u8,
    text: []const u8,
) !void {
    var line_no: usize = 0;
    const list = pkglist.parse(gpa, text, &line_no) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => return r.add(path, line_no, "PL-01", "{t}", .{err}),
    };
    defer list.deinit(gpa);
    for (list.entries) |e| {
        if (!ids.contains(e.citation))
            try r.add(path, e.line, "PK-01", "citation {s} is defined nowhere", .{e.citation});
        // 02-base PK-10 to PK-19: the group's rule comes before any requirement.
        if (std.mem.startsWith(u8, e.citation, "R-"))
            try r.add(path, e.line, "PL-01", "cites {s} before its group's rule", .{e.citation});
    }
    const is_desktop = std.mem.eql(u8, std.fs.path.basename(path), "desktop.list");
    if (list.includes_server != is_desktop)
        try r.add(
            path,
            1,
            "PL-02",
            "desktop.list, and only desktop.list, includes server.list",
            .{},
        );
}

fn checkExpect(gpa: std.mem.Allocator, r: *lint.Report, path: []const u8, text: []const u8) !void {
    var line_no: usize = 0;
    const spec = expect.parse(gpa, text, &line_no) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => return r.add(path, line_no, "R-PIPE-03", "expectation file: {t}", .{err}),
    };
    spec.deinit(gpa);
}

fn checkZon(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    r: *lint.Report,
    path: []const u8,
    text: [:0]const u8,
) !void {
    var tree = try std.zig.Ast.parse(gpa, text, .{ .mode = .zon });
    defer tree.deinit(gpa);
    if (tree.errors.len > 0) {
        const loc = tree.tokenLocation(0, tree.errors[0].token);
        return r.add(path, loc.line + 1, "CF-02", "does not parse as ZON", .{});
    }
    if (!std.mem.eql(u8, path, "conf/base.zon")) return;
    _ = base.parse(gpa, arena, text) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => try r.add(path, 1, "PB-01", "{t}", .{err}),
    };
}

/// LG-02: the line limit of `lint.shellLimit` and no `shellcheck` warning. Without
/// `shellcheck` the script is reported as not run, never as passed (docs/PROCESS.md rule 11).
fn checkShell(
    gpa: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    r: *lint.Report,
    path: []const u8,
    text: []const u8,
    shellcheck: *Shellcheck,
) !void {
    const lines = std.mem.count(u8, text, "\n");
    const max = lint.shellLimit(path);
    if (lines > max) try r.add(path, max + 1, "LG-02", "{d} lines, limit {d}", .{ lines, max });
    if (shellcheck.* == .absent) return;
    const res = std.process.run(gpa, io, .{
        .argv = &.{ "shellcheck", "-s", "sh", "-S", "style", path },
        .cwd = .{ .dir = root },
    }) catch |err| switch (err) {
        error.FileNotFound => {
            shellcheck.* = .absent;
            return;
        },
        else => return err,
    };
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    shellcheck.* = .present;
    if (!res.term.success()) try r.add(
        path,
        1,
        "LG-02",
        "shellcheck reports findings: shellcheck -s sh {s}",
        .{path},
    );
}

/// PL-02 across files: nothing is listed twice within an edition.
fn checkEditions(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    r: *lint.Report,
) !void {
    for ([_]pkglist.Edition{ .server, .desktop }) |edition| {
        var lists: std.ArrayList(pkglist.List) = .empty;
        defer {
            for (lists.items) |l| l.deinit(gpa);
            lists.deinit(gpa);
        }
        var names: std.ArrayList([]const u8) = .empty;
        try names.appendSlice(arena, pkglist.listsOf(edition));
        var i: usize = 0;
        while (i < names.items.len) : (i += 1) {
            const path = try std.fmt.allocPrint(arena, "conf/packages/{s}", .{names.items[i]});
            const text = root.readFileAlloc(
                io,
                path,
                arena,
                .limited(max_file),
            ) catch |err| switch (err) {
                error.FileNotFound => {
                    try r.add(path, 0, "PL-02", "missing; the {t} edition needs it", .{edition});
                    continue;
                },
                else => return err,
            };
            var line_no: usize = 0;
            // A list that does not parse is already a finding of checkList.
            const list = pkglist.parse(gpa, text, &line_no) catch |err| switch (err) {
                error.OutOfMemory => return err,
                else => continue,
            };
            try lists.append(gpa, list);
            if (list.includes_server) try names.append(arena, "server.list");
        }
        if (try pkglist.duplicate(gpa, lists.items)) |name|
            try r.add(
                "conf/packages",
                0,
                "PL-02",
                "{s} is listed twice in the {t} edition",
                .{ name, edition },
            );
    }
}

/// Adds to `ids` every rule or requirement ID that a document defines: the first cell of
/// a table row, such as `| R-NET-02 |` or `| SS-06 |`.
pub fn collectIds(
    arena: std.mem.Allocator,
    ids: *std.StringHashMapUnmanaged(void),
    doc: []const u8,
) !void {
    var it = std.mem.splitScalar(u8, doc, '\n');
    while (it.next()) |line| {
        if (!std.mem.startsWith(u8, line, "| ")) continue;
        const end = std.mem.indexOfScalarPos(u8, line, 2, '|') orelse continue;
        const cell = std.mem.trim(u8, line[2..end], " `");
        if (pkglist.validCitation(cell)) try ids.put(arena, cell, {});
    }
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
    try ids.put(arena.allocator(), "PK-12", {});
    const sp = "# SPDX-License-Identifier: BSD-2-Clause\n";
    // 02-base PK-10 to PK-19: a rule first; a requirement first is a PL-01 finding.
    try checkList(
        testing.allocator,
        &r,
        &ids,
        "conf/packages/server.list",
        sp ++ "curl  # PK-12 R-NET-02\nwget  # PK-99\nnmap  # R-NET-02\n",
    );
    try checkList(
        testing.allocator,
        &r,
        &ids,
        "conf/packages/server.list",
        sp ++ "include server.list\n",
    );
    try checkList(
        testing.allocator,
        &r,
        &ids,
        "conf/packages/desktop.list",
        sp ++ "curl  # R-NET-02\n",
    );
    try checkList(
        testing.allocator,
        &r,
        &ids,
        "conf/packages/desktop.list",
        sp ++ "include server.list\n",
    );
    try checkList(testing.allocator, &r, &ids, "conf/packages/x.list", sp ++ "curl\n");
    try testing.expectEqualStrings(
        "PK-01:3 PL-01:4 PL-02:1 PL-01:2 PL-02:1 PL-01:2 ",
        try rules(&r, arena.allocator()),
    );
}

test "run: a clean tree, then one finding per bad file" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var tmp = testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const io = testing.io;
    try tmp.dir.createDirPath(io, "docs");
    try tmp.dir.createDirPath(io, "conf/packages");
    const ids_md = "| R-NET-02 | T |\n| SS-06 | S |\n| PK-12 | N |\n| PK-13 | S |\n";
    try tmp.dir.writeFile(io, .{ .sub_path = "docs/R.md", .data = ids_md });
    const sp = "# SPDX-License-Identifier: BSD-2-Clause\n";
    try tmp.dir.writeFile(
        io,
        .{ .sub_path = "conf/packages/server.list", .data = sp ++ "curl  # PK-12 R-NET-02\n" },
    );
    try tmp.dir.writeFile(
        io,
        .{ .sub_path = "conf/packages/server-only.list", .data = sp ++ "fail2ban  # PK-13\n" },
    );
    try tmp.dir.writeFile(
        io,
        .{ .sub_path = "conf/packages/desktop.list", .data = sp ++ "include server.list\n" },
    );
    var out: [4096]u8 = undefined;
    var w: Io.Writer = .fixed(&out);
    try testing.expectEqual(
        @as(u8, 0),
        try run(testing.allocator, arena.allocator(), io, tmp.dir, &w),
    );
    try tmp.dir.writeFile(
        io,
        .{
            .sub_path = "conf/packages/desktop.list",
            .data = sp ++ "include server.list\ncurl  # PK-12 R-NET-02\n",
        },
    );
    try tmp.dir.writeFile(io, .{ .sub_path = "Makefile", .data = "all:\n" });
    try tmp.dir.createDirPath(io, ".git");
    try tmp.dir.writeFile(io, .{ .sub_path = ".git/HEAD", .data = "ignored\n" });
    w = .fixed(&out);
    try testing.expectEqual(
        @as(u8, 1),
        try run(testing.allocator, arena.allocator(), io, tmp.dir, &w),
    );
    try testing.expect(std.mem.indexOf(u8, w.buffered(), "Makefile:1: LG-04:") != null);
    try testing.expect(
        std.mem.indexOf(u8, w.buffered(), "curl is listed twice in the desktop edition") != null,
    );
    try testing.expect(std.mem.indexOf(u8, w.buffered(), ".git") == null);
}

test "collectIds reads the first cell of table rows" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var ids: std.StringHashMapUnmanaged(void) = .empty;
    try collectIds(arena.allocator(), &ids,
        \\| ID | Rule |
        \\|---|---|
        \\| SS-06 | fail2ban is not on the desktop. |
        \\| R-NET-02 | Tools present. | M |
        \\| 1 | `ifconfig` |
        \\Text naming PK-09 outside a table.
    );
    try testing.expect(ids.contains("SS-06"));
    try testing.expect(ids.contains("R-NET-02"));
    try testing.expect(!ids.contains("PK-09"));
    try testing.expect(!ids.contains("ID"));
    try testing.expectEqual(@as(u32, 2), ids.count());
}
