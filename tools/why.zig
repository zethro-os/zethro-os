// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `zethro why` (05-shell-tools ZW-01 to ZW-04): where a line of the system comes from. A
//! path answers with the header of 03-installer ST-03 or the citation of its Zethro package,
//! its version and increments; a package name with its line in the package lists; a port
//! with the ruleset's lines that accept it; anything else is not a Zethro line.
//!
//! Invariants: the argument passes `kindOf` before it reaches a path or a command (SC-01);
//! dpkg-query by argument vector (SC-05); nothing is changed.

const std = @import("std");
const Io = std.Io;
const step = @import("setup/step.zig");

pub const Kind = enum { path, port, package, other };

/// ZW-04: what the argument is.
pub fn kindOf(arg: []const u8) Kind {
    if (arg.len == 0 or arg.len > 4096) return .other;
    if (arg[0] == '/') {
        for (arg) |c| if (c < 0x21 or c == 0x7f or c == ';' or c == '`') return .other;
        return .path;
    }
    for (arg) |c| {
        if (!std.ascii.isDigit(c)) break;
    } else {
        const n = std.fmt.parseUnsigned(u16, arg, 10) catch return .other;
        return if (n == 0) .other else .port;
    }
    if (arg.len < 2 or !(std.ascii.isLower(arg[0]) or std.ascii.isDigit(arg[0]))) return .other;
    for (arg) |c| if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and
        std.mem.indexOfScalar(u8, "+.-", c) == null) return .other;
    return .package;
}

/// ST-03: the rule of a managed file's first line; empty when the header names none.
pub fn managedRule(text: []const u8) ?[]const u8 {
    const first = std.mem.sliceTo(text, '\n');
    const tag = "Managed by zethro-setup; rule ";
    const at = std.mem.indexOf(u8, first, tag) orelse return null;
    const rest = first[at + tag.len ..];
    return std.mem.trim(u8, std.mem.sliceTo(rest, ';'), " ");
}

/// ST-18: the files shown as they are, without a header.
pub fn shown(path: []const u8) ?[]const u8 {
    for ([_][]const u8{ "/etc/issue", "/etc/motd.d/zethro" }) |p|
        if (std.mem.eql(u8, path, p)) return "ST-18";
    return null;
}

fn comment(line: []const u8) ?[]const u8 {
    for ([_][]const u8{ "//! ", "// ", "# ", "-- " }) |open|
        if (std.mem.startsWith(u8, line, open)) return line[open.len..];
    return null;
}

/// ZW-01: the first comment line after the SPDX line and the copyright line, past a shebang.
pub fn citation(text: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    var first = lines.next() orelse return null;
    if (std.mem.startsWith(u8, first, "#!")) first = lines.next() orelse return null;
    if (std.mem.indexOf(u8, first, "SPDX-License-Identifier:") == null) return null;
    var next = lines.next() orelse return null;
    // R-DOC-01 (D10.8): past the copyright line.
    if (std.mem.indexOf(u8, next, "Copyright ") != null) next = lines.next() orelse return null;
    return comment(next);
}

/// RP-08: the increments of the changelog's first entry.
pub fn increments(changelog: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, changelog, '\n');
    while (lines.next()) |line| if (std.mem.startsWith(u8, line, "  * ")) return line[4..];
    return null;
}

/// The first package `dpkg-query -S` names, past the lines of a diversion.
pub fn owner(out: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, out, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or std.mem.startsWith(u8, line, "diversion by ")) continue;
        const colon = std.mem.indexOf(u8, line, ": ") orelse continue;
        return std.mem.trim(u8, std.mem.sliceTo(line[0..colon], ','), " ");
    }
    return null;
}

pub const ListHit = struct { list: []const u8, reason: []const u8 };

/// ZW-02: a package's line in the lists, `{name, text}` each, with its comment.
pub fn listLine(lists: []const [2][]const u8, name: []const u8) ?ListHit {
    for (lists) |l| {
        var lines = std.mem.splitScalar(u8, l[1], '\n');
        while (lines.next()) |line| {
            if (line.len == 0 or line[0] == '#' or std.mem.startsWith(u8, line, "include "))
                continue;
            var words = std.mem.tokenizeAny(u8, line, " \t");
            if (!std.mem.eql(u8, words.next() orelse continue, name)) continue;
            const hash = std.mem.indexOfScalar(u8, line, '#') orelse
                return .{ .list = l[0], .reason = "" };
            return .{ .list = l[0], .reason = std.mem.trim(u8, line[hash + 1 ..], " ") };
        }
    }
    return null;
}

pub const PortHit = struct { line: []const u8, comment: ?[]const u8 };

fn dportNames(line: []const u8, port: u16) bool {
    const at = std.mem.indexOf(u8, line, "dport ") orelse return false;
    var rest = line[at + "dport ".len ..];
    if (rest.len > 0 and rest[0] == '{') {
        const close = std.mem.indexOfScalar(u8, rest, '}') orelse return false;
        rest = rest[1..close];
    } else rest = std.mem.sliceTo(rest, ' ');
    var items = std.mem.tokenizeAny(u8, rest, ", ");
    while (items.next()) |i| if ((std.fmt.parseUnsigned(u16, i, 10) catch continue) == port)
        return true;
    return false;
}

/// ZW-03: the lines that accept `port`, each with the nearest comment above it.
pub fn portRules(arena: std.mem.Allocator, text: []const u8, port: u16) ![]const PortHit {
    var out: std.ArrayList(PortHit) = .empty;
    var last: ?[]const u8 = null;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (line.len == 0) continue;
        if (line[0] == '#') {
            last = std.mem.trim(u8, line[1..], " ");
            continue;
        }
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        var accept = false;
        while (words.next()) |word| accept = accept or std.mem.eql(u8, word, "accept");
        if (accept and dportNames(line, port))
            try out.append(arena, .{ .line = line, .comment = last });
    }
    return out.items;
}

pub fn writeManaged(
    w: *Io.Writer,
    path: []const u8,
    rule: []const u8,
    version: []const u8,
    incr: []const u8,
) Io.Writer.Error!void {
    try w.print("{s}: written by zethro-setup {s}, rule {s}\n", .{ path, version, rule });
    try w.print("  increments {s}\n", .{incr});
}

/// ZW-06: where the chapters are installed (05 DV-06).
pub const chapters_dir = "usr/share/doc/zethro/spec";

/// ZW-06: the two digits a citation begins with, before `-` or a space.
pub fn chapterNumber(cite: []const u8) ?[]const u8 {
    if (cite.len < 3 or !std.ascii.isDigit(cite[0]) or !std.ascii.isDigit(cite[1])) return null;
    return if (cite[2] == '-' or cite[2] == ' ') cite[0..2] else null;
}

/// ZW-06: the chapter of `names` numbered `number`, `NN-<name>.md`.
pub fn chapterFile(names: []const []const u8, number: []const u8) ?[]const u8 {
    if (number.len != 2) return null;
    for (names) |n| {
        if (n.len > 6 and std.mem.startsWith(u8, n, number) and n[2] == '-' and
            std.mem.endsWith(u8, n, ".md")) return n;
    }
    return null;
}

/// ZW-06: a line of the chapter's tables begins with `| <id> |`.
pub fn definesRule(chapter: []const u8, id: []const u8) bool {
    if (id.len == 0) return false;
    var lines = std.mem.splitScalar(u8, chapter, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "| ")) continue;
        const rest = line[2..];
        if (std.mem.startsWith(u8, rest, id) and std.mem.startsWith(u8, rest[id.len..], " |"))
            return true;
    }
    return false;
}

pub fn writeChapter(w: *Io.Writer, name: []const u8) Io.Writer.Error!void {
    try w.print("  chapter /{s}/{s}\n", .{ chapters_dir, name });
}

pub const Packaged = struct {
    path: []const u8,
    citation: ?[]const u8,
    package: []const u8,
    version: []const u8,
    increments: []const u8,
};

pub fn writePackaged(w: *Io.Writer, p: Packaged) Io.Writer.Error!void {
    try w.print("{s}: {s}\n", .{ p.path, p.citation orelse "no header" });
    try w.print(
        "  package {s} {s}, increments {s}\n",
        .{ p.package, p.version, p.increments },
    );
}

pub fn writeNot(w: *Io.Writer, what: []const u8) Io.Writer.Error!void {
    try w.print("not a Zethro line: {s}\n", .{what});
}

/// The package lists compiled in, by name (02-base sec. 2).
pub const package_lists = [_][2][]const u8{
    .{ "server.list", @embedFile("list_server") },
    .{ "server-only.list", @embedFile("list_server_only") },
    .{ "desktop.list", @embedFile("list_desktop") },
    .{ "uefi.list", @embedFile("list_uefi") },
    .{ "bios.list", @embedFile("list_bios") },
    .{ "options.list", @embedFile("list_options") },
};

/// A Zethro package's version and the increments of its changelog.
pub fn packageFacts(c: *step.Ctx, name: []const u8) !struct { []const u8, []const u8 } {
    const out = try c.run(&.{ "dpkg-query", "-W", "-f=${Version}", name });
    const version = if (out.ok) std.mem.trim(u8, out.stdout, " \n") else "unknown";
    const log_path = try std.fmt.allocPrint(c.arena, "usr/share/doc/{s}/changelog", .{name});
    const log = try c.read(log_path) orelse "";
    return .{ version, increments(log) orelse "unknown" };
}

const why_run = @import("why_run.zig");
pub const answer = why_run.answer;

test {
    _ = @import("why_test.zig");
}
