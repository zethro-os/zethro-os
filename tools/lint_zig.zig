// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The lint's rules for Zig sources (STANDARD checks marked L): the file parses as Zig 0.17
//! (LG-01), file and function lengths (CS-04), no shell strings (ZT-03), no private names
//! (CS-02).

const std = @import("std");
const lint = @import("lint.zig");
const Report = lint.Report;
const max_file_lines = lint.max_file_lines;
const max_fn_lines = lint.max_fn_lines;

const shell_strings = [_][]const u8{
    "\"/bin/" ++ "sh\"", "\"sh\", " ++ "\"-c\"", "\"/bin/" ++ "bash\"", "\"bash\", " ++ "\"-c\"",
};
/// Zig rules: CS-04 lengths, ZT-03 no shell strings, CS-02 no private names.
pub fn checkZig(r: *Report, gpa: std.mem.Allocator, path: []const u8, text: [:0]const u8) !void {
    var tree = try std.zig.Ast.parse(gpa, text, .{});
    defer tree.deinit(gpa);
    if (tree.errors.len > 0) {
        const loc = tree.tokenLocation(0, tree.errors[0].token);
        return r.add(path, loc.line + 1, "LG-01", "does not parse as Zig 0.17", .{});
    }
    const lines = std.mem.count(u8, text, "\n");
    if (lines > max_file_lines) {
        const msg = "{d} lines, limit {d}";
        try r.add(path, max_file_lines + 1, "CS-04", msg, .{ lines, max_file_lines });
    }
    for (0..tree.nodes.len) |i| {
        const node: std.zig.Ast.Node.Index = @fromBackingInt(@intCast(i));
        if (tree.nodeTag(node) != .fn_decl) continue;
        const first = tree.tokenLocation(0, tree.firstToken(node)).line;
        const span = tree.tokenLocation(0, tree.lastToken(node)).line - first + 1;
        if (span > max_fn_lines) {
            const msg = "function of {d} lines, limit {d}";
            try r.add(path, first + 1, "CS-04", msg, .{ span, max_fn_lines });
        }
    }
    try lint.checkPatterns(r, path, text, &shell_strings, "ZT-03");
    try lint.checkPatterns(r, path, text, &lint.private_names, "CS-02");
}

const testing = std.testing;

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

const spdx = "// SPDX-License-Identifier: Apache-2.0\n";

test "checkZig: function and file length (CS-04)" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    const body_ok = repeat("    _ = 0;\n", max_fn_lines - 2);
    const body_long = repeat("    _ = 0;\n", max_fn_lines - 1);
    try checkZig(
        &f.report,
        testing.allocator,
        "a.zig",
        spdx ++ "fn a() void {\n" ++ body_ok ++ "}\n",
    );
    try checkZig(
        &f.report,
        testing.allocator,
        "b.zig",
        spdx ++ "fn b() void {\n" ++ body_long ++ "}\n",
    );
    try checkZig(
        &f.report,
        testing.allocator,
        "c.zig",
        spdx ++ repeat("const x = 0;\n", max_file_lines),
    );
    try testing.expectEqualStrings("CS-04:2 CS-04:401 ", f.rules());
}

test "checkZig: shell strings (ZT-03) and private names (CS-02)" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    const sh = "\"/bin/" ++ "sh\"";
    const dash_c = "\"sh\", " ++ "\"-c\"";
    const home = "\"/ho" ++ "me/zethro/x\"";
    try checkZig(&f.report, testing.allocator, "a.zig", spdx ++ "const a = " ++ sh ++ ";\n");
    try checkZig(
        &f.report,
        testing.allocator,
        "b.zig",
        spdx ++ "const b = .{ " ++ dash_c ++ " };\n",
    );
    try checkZig(&f.report, testing.allocator, "c.zig", spdx ++ "const c = " ++ home ++ ";\n");
    try checkZig(&f.report, testing.allocator, "d.zig", spdx ++ "// built on " ++ "Or" ++ "bi\n");
    try testing.expectEqualStrings("ZT-03:2 ZT-03:2 CS-02:2 CS-02:2 ", f.rules());
}

test "checkZig: a guest home directory is not a private host path" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    try checkZig(
        &f.report,
        testing.allocator,
        "a.zig",
        spdx ++ "const p = \"/home/tester/.ssh\";\n",
    );
    try testing.expectEqualStrings("", f.rules());
}

test "checkZig: a parse error is a finding" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    try checkZig(&f.report, testing.allocator, "a.zig", spdx ++ "fn (\n");
    try testing.expectEqualStrings("LG-01:2 ", f.rules());
}
