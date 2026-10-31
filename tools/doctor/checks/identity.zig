// SPDX-License-Identifier: Apache-2.0
//! Doctor checks of the system's names (09-testing sec. 5, D10.6): with R-INST-02,
//! `/etc/os-release` as 03-installer IN-16 writes it and, on UEFI, the entry the machine
//! booted labelled `Zethro OS` and first; with R-BASE-02, every Zethro file answering
//! `zethro why` (05-shell-tools ZW-01) and no Zethro-written conffile in `dpkg --verify`.

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;
const why = @import("../../why.zig");
const base = @import("base.zig");

/// R-BASE-02: the listed packages, then every Zethro file and the conffiles.
pub fn packagesAndFiles(c: *step.Ctx, r: *Report) !void {
    try base.packages(c, r);
    try zethroFiles(c, r);
}

/// R-INST-02: the edition, the stage and SSH, then the names and the boot entry.
pub fn stageAndNames(c: *step.Ctx, r: *Report) !void {
    try base.stage(c, r);
    try names(c, r);
}

fn value(text: []const u8, key: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, key) or line.len <= key.len or line[key.len] != '=')
            continue;
        return std.mem.trim(u8, line[key.len + 1 ..], "\"");
    }
    return null;
}

/// IN-16: Zethro's name, Debian's lineage and codename, the release.
pub fn osReleaseOk(text: []const u8, release: []const u8) !void {
    const id = value(text, "ID") orelse "";
    const like = value(text, "ID_LIKE") orelse "";
    if (!std.mem.eql(u8, id, "zethro") or !std.mem.eql(u8, like, "debian")) return error.NotZethro;
    if (!std.mem.eql(u8, value(text, "VERSION_CODENAME") orelse "", "trixie"))
        return error.NoCodename;
    if (!std.mem.eql(u8, value(text, "VERSION_ID") orelse "", release)) return error.WrongRelease;
}

fn field(text: []const u8, key: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| if (std.mem.startsWith(u8, line, key))
        return std.mem.trim(u8, line[key.len..], " ");
    return null;
}

/// IN-16: `BootCurrent` is first in `BootOrder` and its entry is labelled `Zethro OS`.
pub fn efiEntryOk(out: []const u8) !void {
    const current = field(out, "BootCurrent:") orelse return error.NoCurrent;
    const order = field(out, "BootOrder:") orelse return error.NoCurrent;
    var lines = std.mem.splitScalar(u8, out, '\n');
    const label = while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "Boot") or line.len < 10) continue;
        if (!std.mem.eql(u8, line[4..8], current)) continue;
        const rest = std.mem.trimStart(u8, line[8..], "* ");
        break std.mem.trim(u8, std.mem.sliceTo(rest, '\t'), " ");
    } else return error.NoCurrent;
    if (!std.mem.eql(u8, label, "Zethro OS")) return error.NotLabelled;
    if (!std.mem.startsWith(u8, order, current)) return error.NotFirst;
}

/// ST-18: the configuration files `dpkg --verify` names as changed.
pub fn changedConffiles(arena: std.mem.Allocator, out: []const u8) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, out, '\n');
    while (lines.next()) |line| {
        if (line.len < 13 or line[10] != 'c' or line[11] != ' ') continue;
        try list.append(arena, line[12..]);
    }
    return list.items;
}

/// R-INST-02: the names, then on UEFI the boot entry.
pub fn names(c: *step.Ctx, r: *Report) !void {
    const id = "R-INST-02";
    const v = try c.run(&.{ "dpkg-query", "-W", "-f=${Version}", "zethro-setup" });
    const release = std.mem.trim(u8, v.stdout, " \n");
    const text = try c.read("etc/os-release") orelse "";
    if (osReleaseOk(text, release)) {
        try r.add(.ok, id, "os-release: Zethro OS {s}, like Debian, trixie", .{release});
    } else |err| try r.add(.fail, id, "os-release: {t}", .{err});
    if (c.firmware != .uefi) return;
    const efi = try c.run(&.{"efibootmgr"});
    if (efiEntryOk(efi.stdout)) {
        try r.add(.ok, id, "UEFI: booted from the entry Zethro OS, first", .{});
    } else |err| try r.add(.fail, id, "UEFI: {t}", .{err});
}

/// The Zethro files under `/etc` that carry the header of ST-03, by a walk.
fn managedFiles(c: *step.Ctx) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var etc = c.root.openDir(c.io, "etc", .{ .iterate = true }) catch return out.items;
    defer etc.close(c.io);
    var walker = try etc.walk(c.arena);
    defer walker.deinit();
    while (walker.next(c.io) catch null) |e| {
        if (e.kind != .file) continue;
        const rel = try std.fmt.allocPrint(c.arena, "etc/{s}", .{e.path});
        // A managed file is small; reading every large file would weigh on the memory
        // that R-BASE-03 measures next.
        const st = c.root.statFile(c.io, rel, .{}) catch continue;
        if (st.size > 64 * 1024) continue;
        const text = (c.read(rel) catch continue) orelse continue;
        if (why.managedRule(text) != null) try out.append(c.arena, rel);
    }
    return out.items;
}

/// R-BASE-02: every Zethro file answers `zethro why`; no Zethro conffile changed.
pub fn zethroFiles(c: *step.Ctx, r: *Report) !void {
    const id = "R-BASE-02";
    const before = r.count(.fail);
    var n: usize = 0;
    for (try managedFiles(c)) |rel| {
        n += 1;
        const rule = why.managedRule((try c.read(rel)).?).?;
        if (rule.len == 0) try r.add(.fail, id, "/{s}: a header without a rule", .{rel});
    }
    const pkgs = try c.run(&.{ "dpkg-query", "-W", "-f=${Package}\\t${Version}\\n", "zethro-*" });
    var lines = std.mem.splitScalar(u8, pkgs.stdout, '\n');
    while (lines.next()) |line| {
        const name = std.mem.sliceTo(line, '\t');
        if (!std.mem.startsWith(u8, name, "zethro-")) continue;
        _, const incr = try why.packageFacts(c, name);
        if (std.mem.eql(u8, incr, "unknown"))
            try r.add(.fail, id, "{s}: no changelog entry", .{name});
        const files = try c.run(&.{ "dpkg-query", "-L", name });
        var f = std.mem.splitScalar(u8, files.stdout, '\n');
        while (f.next()) |p| n += @intFromBool(p.len > 1);
    }
    const done = "zethro why answers for {d} Zethro files";
    if (r.count(.fail) == before) try r.add(.ok, id, done, .{n});
    try conffiles(c, r);
}

/// ST-18: `dpkg --verify` of the packages whose files Zethro diverts names none of them.
fn conffiles(c: *step.Ctx, r: *Report) !void {
    const id = "R-BASE-02";
    const out = try c.run(&.{ "dpkg", "--verify", "adduser", "base-files" });
    var bad: usize = 0;
    for (try changedConffiles(c.arena, out.stdout)) |p| {
        const written = [_][]const u8{ "/etc/adduser.conf", "/etc/issue", "/etc/os-release" };
        const ours = for (written) |o| {
            if (std.mem.eql(u8, p, o)) break true;
        } else if (try c.read(p[1..])) |text| why.managedRule(text) != null else false;
        if (!ours) continue;
        bad += 1;
        try r.add(.fail, id, "dpkg --verify: {s} changed, a Zethro-written conffile", .{p});
    }
    if (bad == 0) try r.add(.ok, id, "dpkg --verify: no Zethro-written conffile changed", .{});
}

test {
    _ = @import("identity_test.zig");
}
