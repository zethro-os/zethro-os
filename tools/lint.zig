// SPDX-License-Identifier: Apache-2.0
//! Repository lint, part of `zig build check` (STANDARD checks marked L). Every file is
//! classified by an allow-list of kinds; an unknown kind, or a language STANDARD LG-03 and
//! LG-04 do not allow, is a finding. Per kind: ASCII and LF (docs/PROCESS.md rule 9); the
//! columns of CF-05; the SPDX line (R-DOC-01); package lists through `pkglist.zig` with
//! citations checked against the IDs the documents define (PL-01, PL-02); expectation files
//! through `expect.zig`; `conf/base.zon` through `base.zig`; the doctor's coverage
//! (`coverage.zig`); Zig sources for length (CS-04), shell strings (ZT-03), private names
//! (CS-02); shell scripts through `shellcheck`, reported as not run when absent (LG-02,
//! docs/PROCESS.md rule 11).

const std = @import("std");
const lint_repo = @import("lint_repo.zig");
const lint_zig = @import("lint_zig.zig");

/// The Zig rules, in `lint_zig.zig`.
pub const checkZig = lint_zig.checkZig;

pub const max_columns = 100;
pub const max_file_lines = 400;
pub const max_fn_lines = 60;

pub const Kind = enum {
    zig,
    zon,
    list,
    expect,
    shell,
    /// Line-oriented configuration: TOML, preseed, conf, YAML, recipes, units, locks, zsh files.
    config,
    markdown,
    /// Generated HTML of `docs/brief/`: ASCII only (CF-05 rev 2).
    generated_html,
    /// SVG sources and generated `theme/out/` text: no column limit (CF-05 rev 2).
    artwork,
    /// key=value files with no line continuation (`.theme`): no column limit.
    keyvalue,
    /// The installer's debconf templates (`conf/preseed/*.templates`, 03-installer IN-08):
    /// ASCII and columns, no SPDX line, since the template parser takes no comments.
    templates,
    license,
    binary,
    /// The sample programs of `examples/` (05-shell-tools DV-01): C, Python and a Makefile,
    /// shipped to users as data, never built by `zig build` (LG-01, LG-03, LG-04).
    example,
    /// A file named in `exceptions`: ASCII only, until the exception expires.
    excepted,
    forbidden,
};

/// Lint exceptions, each with its reason and the increment that removes it.
pub const Exception = struct { path: []const u8, reason: []const u8, until: []const u8 };

pub const exceptions = [_]Exception{.{
    .path = "theme/render.py",
    .reason = "the website's files in Python until site/ takes them over (04-desktop TH-02)",
    .until = "D09.1",
}};

/// Kind of a path relative to the root, by exception, then directory, then suffix.
pub fn classify(path: []const u8) Kind {
    for (exceptions) |e| if (std.mem.eql(u8, path, e.path)) return .excepted;
    const base = std.fs.path.basename(path);
    if (std.mem.eql(u8, base, "LICENSE") or std.mem.eql(u8, path, "NOTICE") or
        std.mem.eql(u8, path, "theme/LICENSES")) return .license;
    if (std.mem.eql(u8, std.fs.path.dirname(path) orelse "", "examples")) {
        for ([_][]const u8{ "hello.c", "hello.py", "Makefile" }) |e|
            if (std.mem.eql(u8, base, e)) return .example;
    }
    if (std.mem.eql(u8, base, ".gitignore")) return .config;
    // 09-testing MX-04: Lynis test IDs with reasons, not packages.
    if (std.mem.eql(u8, path, "tests/lynis-accepted.list")) return .config;
    const ext = std.fs.path.extension(base);
    if (std.mem.eql(u8, ext, ".templates"))
        return if (std.mem.eql(u8, std.fs.path.dirname(path) orelse "", "conf/preseed"))
            .templates
        else
            .forbidden;
    if (std.mem.startsWith(u8, path, "docs/brief/") and std.mem.eql(u8, ext, ".html"))
        return .generated_html;
    const suffixes = [_]struct { []const u8, Kind }{
        .{ ".zig", .zig },        .{ ".zon", .zon },      .{ ".list", .list },
        .{ ".expect", .expect },  .{ ".sh", .shell },     .{ ".toml", .config },
        .{ ".cfg", .config },     .{ ".conf", .config },  .{ ".yaml", .config },
        .{ ".recipe", .config },  .{ ".md", .markdown },  .{ ".svg", .artwork },
        .{ ".theme", .keyvalue }, .{ ".png", .binary },   .{ ".pdf", .binary },
        .{ ".ico", .binary },     .{ ".yml", .config },   .{ ".service", .config },
        .{ ".lock", .config },    .{ ".zsh", .config },   .{ ".xml", .config },
        .{ ".lua", .config },     .{ ".json", .config },  .{ ".micro", .config },
        .{ ".nanorc", .config },  .{ ".ini", .config },   .{ ".desktop", .config },
        .{ ".part", .config },    .{ ".timer", .config }, .{ ".1", .config },
        .{ ".8", .config },
    };
    for (suffixes) |s| if (std.mem.eql(u8, ext, s[0])) return s[1];
    return .forbidden;
}

pub const Finding = struct { path: []const u8, line: usize, rule: []const u8, msg: []const u8 };

/// Findings of one run. Strings live in the arena.
pub const Report = struct {
    arena: std.mem.Allocator,
    items: std.ArrayList(Finding) = .empty,

    pub fn add(
        r: *Report,
        path: []const u8,
        line: usize,
        rule: []const u8,
        comptime fmt: []const u8,
        args: anytype,
    ) !void {
        const msg = try std.fmt.allocPrint(r.arena, fmt, args);
        try r.items.append(r.arena, .{ .path = path, .line = line, .rule = rule, .msg = msg });
    }
};

fn needsSpdx(kind: Kind) bool {
    return switch (kind) {
        .zig, .zon, .list, .expect, .shell, .config, .example => true,
        else => false,
    };
}

fn hasColumns(kind: Kind) bool {
    return switch (kind) {
        .zig, .zon, .list, .expect, .shell, .config, .markdown, .license, .example => true,
        .templates => true,
        else => false,
    };
}

/// Text rules every kind but binary shares: ASCII, LF, trailing blanks, columns, SPDX.
pub fn checkText(r: *Report, path: []const u8, kind: Kind, text: []const u8) !void {
    var it = std.mem.splitScalar(u8, text, '\n');
    var n: usize = 0;
    while (it.next()) |line| {
        n += 1;
        if (std.mem.endsWith(u8, line, "\r")) {
            try r.add(path, n, "CF-05", "CR LF line ending", .{});
        } else if (std.mem.indexOfNone(u8, line, &printable)) |col| {
            try r.add(
                path,
                n,
                "CF-05",
                "byte 0x{X:0>2} outside printable ASCII at column {d}",
                .{ line[col], col + 1 },
            );
        } else if (std.mem.endsWith(u8, line, " ") or std.mem.endsWith(u8, line, "\t")) {
            try r.add(path, n, "CF-05", "trailing blank", .{});
        } else if (hasColumns(kind) and line.len > max_columns and
            !(kind == .markdown and std.mem.startsWith(u8, line, "|")))
        {
            try r.add(path, n, "CF-05", "{d} columns, limit {d}", .{ line.len, max_columns });
        }
    }
    if (!needsSpdx(kind)) return;
    var lines = std.mem.splitScalar(u8, text, '\n');
    const first = lines.first();
    const header = if (std.mem.startsWith(u8, first, "#!")) lines.next() orelse "" else first;
    // An XML file carries the line as a comment, `<!-- ... -->`.
    const spdx = "SPDX-License-Identifier: Apache-2.0";
    if (!std.mem.endsWith(u8, std.mem.trimEnd(u8, header, " ->"), spdx))
        try r.add(path, 1, "R-DOC-01", "first line is not the SPDX line of Apache-2.0", .{});
}

const printable = blk: {
    var set: [96]u8 = undefined;
    set[0] = '\t';
    for (0x20..0x7f, 1..) |c, i| set[i] = c;
    break :blk set;
};

/// CS-02: the hosts of docs/PROCESS.md sec. 4 and their account's home; a guest path is not one.
pub const private_names = [_][]const u8{ "/ho" ++ "me/zethro", "Or" ++ "bi", "Fu" ++ "ry" };

pub fn checkPatterns(
    r: *Report,
    path: []const u8,
    text: []const u8,
    patterns: []const []const u8,
    rule: []const u8,
) !void {
    var it = std.mem.splitScalar(u8, text, '\n');
    var n: usize = 0;
    while (it.next()) |line| {
        n += 1;
        for (patterns) |p| if (std.mem.indexOf(u8, line, p) != null)
            try r.add(path, n, rule, "contains {s}", .{p});
    }
}

/// LG-02: the line limit of a shell file; a session fragment of `conf/xsession/` and the
/// login environment `conf/shell/profile-*.sh` have 30.
pub fn shellLimit(path: []const u8) usize {
    const short = std.mem.startsWith(u8, path, "conf/xsession/") or
        std.mem.startsWith(u8, path, "conf/shell/profile-");
    return if (short) 30 else 50;
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 2) {
        try w.writeAll("usage: lint ROOT\n");
        try w.flush();
        return 2;
    }
    var root = try std.Io.Dir.cwd().openDir(init.io, args[1], .{ .iterate = true });
    defer root.close(init.io);
    const status = try lint_repo.run(init.gpa, arena, init.io, root, w);
    try w.flush();
    return status;
}

test {
    _ = lint_repo;
    _ = lint_zig;
    _ = @import("lint_matrix.zig");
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
        .{ ".github/workflows/check.yml", .config },
        .{ "conf/systemd/zethro-setup.service", .config },
        .{ "conf/packages/pool.lock", .config },
        .{ "conf/shell/zethro-10-shell.zsh", .config },
        .{ "conf/xfce/xfwm4.xml", .config },
        .{ ".gitignore", .config },
        .{ "docs/STANDARD.md", .markdown },
        .{ "docs/brief/zethro-os-brief.html", .generated_html },
        .{ "theme/icons/src/web.svg", .artwork },
        .{ "theme/out/icons/dark/scalable/zethro-web.svg", .artwork },
        .{ "theme/icons/index.theme", .keyvalue },
        .{ "LICENSE", .license },
        .{ "theme/LICENSES", .license },
        .{ "NOTICE", .license },
        .{ "conf/man/zethro.1", .config },
        .{ "conf/man/zethro-update.8", .config },
        .{ "tests/lynis-accepted.list", .config },
        .{ "conf/editors/zethro.lua", .config },
        .{ "conf/editors/micro-settings.json", .config },
        .{ "conf/editors/zethro.micro", .config },
        .{ "conf/editors/skel.nanorc", .config },
        .{ "conf/editors/lite-xl.desktop", .config },
        .{ "conf/mc/default.ini", .config },
        .{ "conf/preseed/zethro.templates", .templates },
        .{ "conf/zethro.templates", .forbidden },
        .{ "examples/hello.c", .example },
        .{ "examples/hello.py", .example },
        .{ "examples/Makefile", .example },
        .{ "examples/sub/Makefile", .forbidden },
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
    try checkText(
        &f.report,
        "c.toml",
        .config,
        "# SPDX-License-Identifier: Apache-2.0\n# Copyright 2026 George Vasilache " ++
            "<george@zethro.pro>\n" ++ repeat("w", max_columns) ++ "\n",
    );
    try testing.expectEqualStrings("CF-05:3 ", f.rules());
}

test "checkText: the SPDX line and the copyright line on code and configuration only" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    const c = "Copyright 2026 George Vasilache <george@zethro.pro>";
    const zig = "// SPDX-License-Identifier: Apache-2.0\n// " ++ c ++ "\n";
    try checkText(&f.report, "a.zig", .zig, zig);
    const list = "# SPDX-License-Identifier: Apache-2.0\n# " ++ c ++ "\n";
    try checkText(&f.report, "a.list", .list, list);
    try checkText(
        &f.report,
        "a.sh",
        .shell,
        "#!/bin/sh\n# SPDX-License-Identifier: Apache-2.0\n# " ++ c ++ "\n",
    );
    try checkText(&f.report, "a.md", .markdown, "# Title\n");
    // An XML file carries the lines as comments; a manual page as groff's.
    try checkText(
        &f.report,
        "a.xml",
        .config,
        "<!-- SPDX-License-Identifier: Apache-2.0 -->\n<!-- " ++ c ++ " -->\n",
    );
    try checkText(&f.report, "b.zig", .zig, "const std = @import(\"std\");\n");
    try checkText(&f.report, "b.toml", .config, "# SPDX-License-Identifier: MIT\n# " ++ c ++ "\n");
    try checkText(&f.report, "b.xml", .config, "<!-- SPDX-License-Identifier: MIT -->\n");
    // The licence before D10.3 is no longer the project's.
    try checkText(&f.report, "c.zig", .zig, "// SPDX-License-Identifier: BSD-2-Clause\n");
    // D10.8: the copyright line follows the SPDX line.
    try checkText(&f.report, "d.zig", .zig, "// SPDX-License-Identifier: Apache-2.0\n//! x\n");
    try checkText(&f.report, "b.sh", .shell, "#!/bin/sh\n# SPDX-License-Identifier: Apache-2.0\n");
    const want = "R-DOC-01:1 R-DOC-01:1 R-DOC-01:1 R-DOC-01:1 R-DOC-01:2 R-DOC-01:3 ";
    try testing.expectEqualStrings(want, f.rules());
}

test "checkText: a manual page ends with AUTHOR, then COPYRIGHT (05 DV-03)" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    const head = ".\\\" SPDX-License-Identifier: Apache-2.0\n.\\\" Copyright 2026 George " ++
        "Vasilache <george@zethro.pro>\n.TH X 1\n.SH NAME\nx\n";
    const tail = ".SH AUTHOR\nWritten by George Vasilache <george@zethro.pro>.\n" ++
        ".SH COPYRIGHT\nCopyright 2026 George Vasilache. Apache License 2.0.\n";
    try checkText(&f.report, "conf/man/x.1", .config, head ++ tail);
    try checkText(&f.report, "conf/man/y.8", .config, head);
    try testing.expectEqualStrings("DV-03:1 ", f.rules());
}

test "checkText: excepted files keep the ASCII rule" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    try checkText(&f.report, "theme/render.py", .excepted, repeat("x", 120) ++ "\n\xe2\x80\x94\n");
    try testing.expectEqualStrings("CF-05:2 ", f.rules());
}

test "shellLimit: 50 lines, 30 for a session fragment or the login environment (LG-02)" {
    try testing.expectEqual(@as(usize, 50), shellLimit("conf/preseed/late.sh"));
    try testing.expectEqual(@as(usize, 30), shellLimit("conf/xsession/56zethro-xdg.sh"));
    try testing.expectEqual(@as(usize, 30), shellLimit("conf/shell/profile-server.sh"));
}
