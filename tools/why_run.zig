// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The answer of `zethro why` for one argument (05-shell-tools ZW-01 to ZW-04), on the
//! functions of `why.zig`: true for a Zethro answer, false for `not a Zethro line`.

const std = @import("std");
const Io = std.Io;
const step = @import("setup/step.zig");
const why = @import("why.zig");

const ruleset = "etc/nftables.d/zethro.nft";
const local_dir = "etc/zethro/local";

pub fn answer(c: *step.Ctx, w: *Io.Writer, arg: []const u8) !bool {
    return switch (why.kindOf(arg)) {
        .path => path(c, w, arg),
        .package => package(c, w, arg),
        .port => port(c, w, try std.fmt.parseUnsigned(u16, arg, 10)),
        .other => {
            try why.writeNot(w, arg);
            return false;
        },
    };
}

fn path(c: *step.Ctx, w: *Io.Writer, p: []const u8) !bool {
    const text = c.read(p[1..]) catch null;
    const rule = why.shown(p) orelse if (text) |x| why.managedRule(x) else null;
    if (rule) |r| {
        const version, const incr = try why.packageFacts(c, "zethro-setup");
        try why.writeManaged(w, p, r, version, incr);
        if (try chapter(c, null, r)) |name| try why.writeChapter(w, name);
        return true;
    }
    const out = try c.run(&.{ "dpkg-query", "-S", p });
    const pkg = (if (out.ok) why.owner(out.stdout) else null) orelse {
        try why.writeNot(w, "no package owns it");
        return false;
    };
    if (!std.mem.startsWith(u8, pkg, "zethro-")) {
        try why.writeNot(w, pkg);
        return false;
    }
    const version, const incr = try why.packageFacts(c, pkg);
    const cite = if (text) |x| why.citation(x) else null;
    try why.writePackaged(w, .{
        .path = p,
        .citation = cite,
        .package = pkg,
        .version = version,
        .increments = incr,
    });
    const number = if (cite) |x| why.chapterNumber(x) else null;
    if (try chapter(c, number, null)) |name| try why.writeChapter(w, name);
    return true;
}

/// ZW-06: the installed chapter of a citation's number or of a rule; none when the chapters
/// are not installed.
fn chapter(c: *step.Ctx, number: ?[]const u8, rule: ?[]const u8) !?[]const u8 {
    var dir = c.root.openDir(c.io, why.chapters_dir, .{ .iterate = true }) catch return null;
    defer dir.close(c.io);
    var names: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(c.io)) |e| {
        if (e.kind == .file) try names.append(c.arena, try c.arena.dupe(u8, e.name));
    }
    std.mem.sort([]const u8, names.items, {}, lessThan);
    if (number) |n| return why.chapterFile(names.items, n);
    const id = rule orelse return null;
    for (names.items) |name| {
        if (why.chapterFile(names.items, name[0..@min(2, name.len)]) == null) continue;
        const rel = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ why.chapters_dir, name });
        const text = try c.read(rel) orelse continue;
        if (why.definesRule(text, id)) return name;
    }
    return null;
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

fn package(c: *step.Ctx, w: *Io.Writer, name: []const u8) !bool {
    if (std.mem.startsWith(u8, name, "zethro-")) {
        const version, const incr = try why.packageFacts(c, name);
        try w.print("{s}: Zethro's package {s}, increments {s}\n", .{ name, version, incr });
        return true;
    }
    const hit = why.listLine(&why.package_lists, name) orelse {
        try w.print("not a Zethro line: {s} is Debian's\n", .{name});
        return false;
    };
    try w.print("{s}: {s} ({s})\n", .{ name, hit.reason, hit.list });
    return true;
}

fn port(c: *step.Ctx, w: *Io.Writer, n: u16) !bool {
    var found = false;
    if (try c.read(ruleset)) |text| for (try why.portRules(c.arena, text, n)) |h| {
        try w.print("port {d}: {s}\n", .{ n, h.line });
        if (h.comment) |cm| try w.print("  {s}\n", .{cm});
        found = true;
    };
    var dir = c.root.openDir(c.io, local_dir, .{ .iterate = true }) catch null;
    if (dir) |*d| {
        defer d.close(c.io);
        var it = d.iterate();
        while (try it.next(c.io)) |e| {
            const local = std.mem.startsWith(u8, e.name, "nftables") and
                std.mem.endsWith(u8, e.name, ".conf");
            if (!local) continue;
            const rel = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ local_dir, e.name });
            const text = try c.read(rel) orelse continue;
            for (try why.portRules(c.arena, text, n)) |h| {
                try w.print("port {d}: {s}\n  the administrator's, /{s}\n", .{ n, h.line, rel });
                found = true;
            }
        }
    }
    if (!found) try w.print("not a Zethro line: port {d} is not opened\n", .{n});
    return found;
}
