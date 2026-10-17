// SPDX-License-Identifier: BSD-2-Clause
//! Repository lint, part of `zig build check` (HACKING checks marked L).
//!
//! Every file under the root is classified by an allow-list of kinds; a file of no known
//! kind, or of a language HACKING LG-03 and LG-04 do not allow, is a finding. Per kind:
//! ASCII and LF (AGENTS.md rule 9, CF-05); the column limit of CF-05 (rev 2); the SPDX
//! line (R-DOC-01); package lists through `pkglist.zig` with citations checked against
//! the IDs the documents define (PL-01, PL-02); expectation files through `expect.zig`;
//! `conf/base.zon` through `base.zig`; Zig sources for file and function length (CS-04),
//! shell strings (ZT-03) and private names (CS-02); shell scripts through `shellcheck`
//! when present (LG-02), reported as not run when absent (AGENTS.md rule 11).

const std = @import("std");

pub const max_columns = 100;
pub const max_file_lines = 400;
pub const max_fn_lines = 60;

pub const Kind = enum {
    zig,
    zon,
    list,
    expect,
    shell,
    /// Line-oriented configuration: TOML, preseed, conf, YAML, recipes, .gitignore.
    config,
    markdown,
    /// Generated HTML of `docs/brief/`: ASCII only (CF-05 rev 2).
    generated_html,
    /// SVG sources and generated `theme/out/` text: no column limit (CF-05 rev 2).
    artwork,
    /// key=value files with no line continuation (`.theme`): no column limit.
    keyvalue,
    license,
    binary,
    /// A file named in `exceptions`: ASCII only, until the exception expires.
    excepted,
    forbidden,
};

/// Lint exceptions, each with its reason and the increment that removes it.
pub const Exception = struct { path: []const u8, reason: []const u8, until: []const u8 };

pub const exceptions = [_]Exception{.{
    .path = "theme/render.py",
    .reason = "interim renderer in Python until tools/theme.zig replaces it (04-desktop ID-02)",
    .until = "D03.2",
}};

/// Kind of a path relative to the root, by exception, then directory, then suffix.
pub fn classify(path: []const u8) Kind {
    _ = path;
    return .forbidden;
}

pub const Finding = struct { path: []const u8, line: usize, rule: []const u8, msg: []const u8 };

/// Findings of one run. Strings live in the arena.
pub const Report = struct {
    arena: std.mem.Allocator,
    items: std.ArrayList(Finding) = .empty,

    pub fn add(r: *Report, path: []const u8, line: usize, rule: []const u8, comptime fmt: []const u8, args: anytype) !void {
        const msg = try std.fmt.allocPrint(r.arena, fmt, args);
        try r.items.append(r.arena, .{ .path = path, .line = line, .rule = rule, .msg = msg });
    }
};

/// Text rules every kind but binary shares: ASCII, LF, trailing blanks, columns, SPDX.
pub fn checkText(r: *Report, path: []const u8, kind: Kind, text: []const u8) !void {
    _ = r;
    _ = path;
    _ = kind;
    _ = text;
}

/// Zig rules: CS-04 lengths, ZT-03 no shell strings, CS-02 no private names.
pub fn checkZig(r: *Report, gpa: std.mem.Allocator, path: []const u8, text: [:0]const u8) !void {
    _ = r;
    _ = gpa;
    _ = path;
    _ = text;
}

/// Adds to `ids` every rule or requirement ID that a document defines: the first cell of
/// a table row, such as `| R-NET-02 |` or `| SS-06 |`.
pub fn collectIds(arena: std.mem.Allocator, ids: *std.StringHashMapUnmanaged(void), doc: []const u8) !void {
    _ = arena;
    _ = ids;
    _ = doc;
}

pub fn main(init: std.process.Init) !u8 {
    _ = init;
    return 2;
}

const testing = std.testing;

/// Comptime text repetition for test inputs (the `**` operator is gone in Zig 0.17).
fn repeat(comptime s: []const u8, comptime n: usize) *const [s.len * n]u8 {
    const text = comptime blk: {
        @setEvalBranchQuota(n + 1000);
        var out: [s.len * n]u8 = undefined;
        for (0..n) |i| @memcpy(out[i * s.len ..][0..s.len], s);
        break :blk out;
    };
    return &text;
}

const Fixture = struct {
    arena: std.heap.ArenaAllocator,
    report: Report,

    fn init(f: *Fixture) void {
        f.arena = .init(testing.allocator);
        f.report = .{ .arena = f.arena.allocator() };
    }

    fn rules(f: *Fixture) []const u8 {
        var out: std.ArrayList(u8) = .empty;
        for (f.report.items.items) |i| {
            out.print(f.arena.allocator(), "{s}:{d} ", .{ i.rule, i.line }) catch @panic("oom");
        }
        return out.items;
    }
};

test "classify by exception, directory and suffix" {
    const cases = [_]struct { []const u8, Kind }{
        .{ "tools/lint.zig", .zig },
        .{ "build.zig.zon", .zon },
        .{ "conf/base.zon", .zon },
        .{ "conf/packages/server.list", .list },
        .{ "tests/matrix/stock-uefi.expect", .expect },
        .{ "conf/preseed/late.sh", .shell },
        .{ "conf/shell/starship.toml", .config },
        .{ "conf/preseed/zethro.cfg", .config },
        .{ "conf/preseed/partman.recipe", .config },
        .{ ".gitignore", .config },
        .{ "docs/HACKING.md", .markdown },
        .{ "docs/brief/zethro-os-brief.html", .generated_html },
        .{ "theme/icons/src/web.svg", .artwork },
        .{ "theme/out/icons/dark/scalable/zethro-web.svg", .artwork },
        .{ "theme/icons/index.theme", .keyvalue },
        .{ "LICENSE", .license },
        .{ "theme/out/core/zethro-core-16.png", .binary },
        .{ "docs/brief/Zethro-OS-brief.pdf", .binary },
        .{ "theme/out/web/favicon.ico", .binary },
        .{ "theme/render.py", .excepted },
        .{ "tools/gen.py", .forbidden },
        .{ "Makefile", .forbidden },
        .{ "tools/x.c", .forbidden },
        .{ "theme/__pycache__/render.cpython-313.pyc", .forbidden },
    };
    for (cases) |c| try testing.expectEqual(c[1], classify(c[0]));
}

test "checkText: ASCII, LF, trailing blanks" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    try checkText(&f.report, "a.md", .markdown, "ok\ncaf\xc3\xa9\nx\r\ny \n");
    try testing.expectEqualStrings("CF-05:2 CF-05:3 CF-05:4 ", f.rules());
}

test "checkText: columns bind prose and code, not tables, artwork or generated HTML" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    const long = repeat("w", max_columns + 1);
    try checkText(&f.report, "a.md", .markdown, "| " ++ long ++ " |\n" ++ long ++ "\n");
    try checkText(&f.report, "a.svg", .artwork, long ++ "\n");
    try checkText(&f.report, "a.theme", .keyvalue, long ++ "\n");
    try checkText(&f.report, "b.html", .generated_html, long ++ "\n");
    try checkText(&f.report, "c.toml", .config, "# SPDX-License-Identifier: BSD-2-Clause\n" ++ repeat("w", max_columns) ++ "\n");
    try testing.expectEqualStrings("CF-05:2 ", f.rules());
}

test "checkText: SPDX line on code and configuration only" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    try checkText(&f.report, "a.zig", .zig, "// SPDX-License-Identifier: BSD-2-Clause\n");
    try checkText(&f.report, "a.list", .list, "# SPDX-License-Identifier: BSD-2-Clause\n");
    try checkText(&f.report, "a.sh", .shell, "#!/bin/sh\n# SPDX-License-Identifier: BSD-2-Clause\n");
    try checkText(&f.report, "a.md", .markdown, "# Title\n");
    try checkText(&f.report, "b.zig", .zig, "const std = @import(\"std\");\n");
    try checkText(&f.report, "b.toml", .config, "# SPDX-License-Identifier: MIT\n");
    try testing.expectEqualStrings("R-DOC-01:1 R-DOC-01:1 ", f.rules());
}

test "checkText: excepted files keep the ASCII rule" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    try checkText(&f.report, "theme/render.py", .excepted, repeat("x", 120) ++ "\n\xe2\x80\x94\n");
    try testing.expectEqualStrings("CF-05:2 ", f.rules());
}

const spdx = "// SPDX-License-Identifier: BSD-2-Clause\n";

test "checkZig: function and file length (CS-04)" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    const body_ok = repeat("    _ = 0;\n", max_fn_lines - 2);
    const body_long = repeat("    _ = 0;\n", max_fn_lines - 1);
    try checkZig(&f.report, testing.allocator, "a.zig", spdx ++ "fn a() void {\n" ++ body_ok ++ "}\n");
    try checkZig(&f.report, testing.allocator, "b.zig", spdx ++ "fn b() void {\n" ++ body_long ++ "}\n");
    try checkZig(&f.report, testing.allocator, "c.zig", spdx ++ repeat("const x = 0;\n", max_file_lines));
    try testing.expectEqualStrings("CS-04:2 CS-04:401 ", f.rules());
}

test "checkZig: shell strings (ZT-03) and private names (CS-02)" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    const sh = "\"/bin/" ++ "sh\"";
    const dash_c = "\"sh\", " ++ "\"-c\"";
    const home = "\"/ho" ++ "me/x\"";
    try checkZig(&f.report, testing.allocator, "a.zig", spdx ++ "const a = " ++ sh ++ ";\n");
    try checkZig(&f.report, testing.allocator, "b.zig", spdx ++ "const b = .{ " ++ dash_c ++ " };\n");
    try checkZig(&f.report, testing.allocator, "c.zig", spdx ++ "const c = " ++ home ++ ";\n");
    try checkZig(&f.report, testing.allocator, "d.zig", spdx ++ "// built on " ++ "Or" ++ "bi\n");
    try testing.expectEqualStrings("ZT-03:2 ZT-03:2 CS-02:2 CS-02:2 ", f.rules());
}

test "checkZig: a parse error is a finding" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    try checkZig(&f.report, testing.allocator, "a.zig", spdx ++ "fn (\n");
    try testing.expectEqualStrings("LG-01:2 ", f.rules());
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
