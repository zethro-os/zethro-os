// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The point release of 08-pipeline RL-01 to RL-03, its text work: the netinst Debian's
//! signed `SHA256SUMS` names, compared with the pin; the index's date and version; the pool
//! lock from the resolution, and its header; `conf/base.zon` from its template; the version's
//! patch number; the branch and the commit message. `point_run.zig` runs the commands.
//!
//! Invariants: a name, a version or a field reaches a file or a command only after its
//! allow-list (SC-02): the netinst's name by `parseName`, packages and versions by
//! `pkglist.zig`, a pool path by `poollock.validFilename`, digests as 64 lower-case hex.

const std = @import("std");
const Io = std.Io;
const base = @import("base.zig");
const pkglist = @import("pkglist.zig");
const poollock = @import("poollock.zig");

pub const Release = struct { major: u16, minor: u16, patch: u16 };

pub const Netinst = struct { name: []const u8, release: Release, sha256: []const u8 };

pub const Verdict = enum { newer, current, older, other_major };

pub const Pkg = struct { name: []const u8, version: []const u8 };

/// The day of an index (`YYYY-MM-DD`) and the first snapshot after it (RL-03).
pub const Day = struct { day: [10]u8, snapshot: [16]u8 };

/// What `baseText` writes beside the fields it keeps.
pub const New = struct { release: Release, sha256: []const u8, day: [10]u8, snapshot: [16]u8 };

const prefix = "debian-";
const suffix = "-amd64-netinst.iso";

/// `debian-M.m.p-amd64-netinst.iso`, each number one to three digits.
pub fn parseName(name: []const u8) ?Release {
    if (!std.mem.startsWith(u8, name, prefix) or !std.mem.endsWith(u8, name, suffix)) return null;
    if (name.len <= prefix.len + suffix.len) return null;
    var parts = std.mem.splitScalar(u8, name[prefix.len .. name.len - suffix.len], '.');
    var n: [3]u16 = undefined;
    for (&n) |*x| {
        const p = parts.next() orelse return null;
        if (p.len == 0 or p.len > 3) return null;
        for (p) |c| if (!std.ascii.isDigit(c)) return null;
        x.* = std.fmt.parseInt(u16, p, 10) catch return null;
    }
    if (parts.next() != null) return null;
    return .{ .major = n[0], .minor = n[1], .patch = n[2] };
}

fn hex64(s: []const u8) bool {
    if (s.len != 64) return false;
    for (s) |c| if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return false;
    return true;
}

/// The one netinst line of `sums`; none when there are none or several.
pub fn netinst(sums: []const u8) ?Netinst {
    var found: ?Netinst = null;
    var it = std.mem.splitScalar(u8, sums, '\n');
    while (it.next()) |line| {
        if (line.len < 66 or !std.mem.eql(u8, line[64..66], "  ")) continue;
        const r = parseName(line[66..]) orelse continue;
        if (!hex64(line[0..64]) or found != null) return null;
        found = .{ .name = line[66..], .release = r, .sha256 = line[0..64] };
    }
    return found;
}

pub fn compare(pin: Release, got: Release) Verdict {
    if (got.major != pin.major) return .other_major;
    const a = [2]u16{ pin.minor, pin.patch };
    const b = [2]u16{ got.minor, got.patch };
    return switch (std.mem.order(u16, &b, &a)) {
        .gt => .newer,
        .eq => .current,
        .lt => .older,
    };
}

/// The release's own directory on Debian's CD host (RL-01, PB-05).
pub fn imageUrl(buf: []u8, r: Release) ![]const u8 {
    const f = "https://cdimage.debian.org/debian-cd/{d}.{d}.{d}/amd64/iso-cd";
    return std.fmt.bufPrint(buf, f, .{ r.major, r.minor, r.patch });
}

fn field(text: []const u8, name: []const u8) ?[]const u8 {
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |line| if (std.mem.startsWith(u8, line, name)) return line[name.len..];
    return null;
}

/// `Version: M.m` of an `InRelease` is the release's (RL-02).
pub fn indexVersion(in_release: []const u8, r: Release) bool {
    var buf: [16]u8 = undefined;
    const want = std.fmt.bufPrint(&buf, "{d}.{d}", .{ r.major, r.minor }) catch return false;
    const got = field(in_release, "Version: ") orelse return false;
    return std.mem.eql(u8, got, want);
}

const months = [_][]const u8{
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
};

/// The `Date:` of an `InRelease`, `Sat, 12 Sep 2026 07:55:41 UTC`: its day and the snapshot
/// of the day after it at midnight (RL-03).
pub fn indexDate(in_release: []const u8) error{BadIndex}!Day {
    const v = field(in_release, "Date: ") orelse return error.BadIndex;
    var it = std.mem.splitScalar(u8, v, ' ');
    var p: [6][]const u8 = undefined;
    for (&p) |*x| x.* = it.next() orelse return error.BadIndex;
    if (it.next() != null or !std.mem.eql(u8, p[5], "UTC")) return error.BadIndex;
    const day = std.fmt.parseInt(u8, p[1], 10) catch return error.BadIndex;
    const year = std.fmt.parseInt(u16, p[3], 10) catch return error.BadIndex;
    var month: u8 = 0;
    for (months, 1..) |m, i| if (std.mem.eql(u8, m, p[2])) {
        month = @intCast(i);
    };
    if (month == 0 or year < 2000 or year > 2999) return error.BadIndex;
    const ms: std.time.epoch.Month = @fromBackingInt(@intCast(month));
    const last = std.time.epoch.getDaysInMonth(year, ms);
    if (day < 1 or day > last) return error.BadIndex;
    var next = .{ year, month, day + 1 };
    if (next[2] > last) next = .{ year, month + 1, 1 };
    if (next[1] > 12) next = .{ year + 1, 1, 1 };
    var out: Day = undefined;
    _ = std.fmt.bufPrint(&out.day, "{d}-{d:0>2}-{d:0>2}", .{ year, month, day }) catch
        return error.BadIndex;
    _ = std.fmt.bufPrint(&out.snapshot, "{d}{d:0>2}{d:0>2}T000000Z", next) catch
        return error.BadIndex;
    return out;
}

/// `.version = "X.Y.Z"` of `build.zig.zon` with Z raised by one; the rest unchanged.
pub fn bumpPatch(gpa: std.mem.Allocator, zon: []const u8) ![]u8 {
    const name = ".version = \"";
    const at = (std.mem.indexOf(u8, zon, name) orelse return error.BadManifest) + name.len;
    const end = std.mem.indexOfScalarPos(u8, zon, at, '"') orelse return error.BadManifest;
    const v = zon[at..end];
    const dot = std.mem.lastIndexOfScalar(u8, v, '.') orelse return error.BadManifest;
    if (std.mem.count(u8, v, ".") != 2) return error.BadManifest;
    const patch = std.fmt.parseInt(u16, v[dot + 1 ..], 10) catch return error.BadManifest;
    return std.fmt.allocPrint(gpa, "{s}{d}{s}", .{ zon[0 .. at + dot + 1], patch + 1, zon[end..] });
}

fn pkg(name: []const u8, version: []const u8) ?Pkg {
    if (!pkglist.validName(name) or !pkglist.validVersion(version)) return null;
    return .{ .name = name, .version = version };
}

/// The packages `apt-get -s install` would install: `Inst <name> (<version> ...`.
pub fn installs(arena: std.mem.Allocator, out: []const u8) ![]const Pkg {
    var list: std.ArrayList(Pkg) = .empty;
    var it = std.mem.splitScalar(u8, out, '\n');
    while (it.next()) |line| {
        if (!std.mem.startsWith(u8, line, "Inst ")) continue;
        var words = std.mem.splitScalar(u8, line["Inst ".len..], ' ');
        const name = words.next() orelse return error.BadResolve;
        const v = words.next() orelse return error.BadResolve;
        if (v.len < 2 or v[0] != '(') return error.BadResolve;
        try list.append(arena, pkg(name, v[1..]) orelse return error.BadResolve);
    }
    return list.items;
}

/// Name and version of each stanza of a `Packages` file.
pub fn packagesOf(arena: std.mem.Allocator, text: []const u8) ![]const Pkg {
    var list: std.ArrayList(Pkg) = .empty;
    var stanzas = std.mem.splitSequence(u8, text, "\n\n");
    while (stanzas.next()) |s| {
        const name = field(s, "Package: ") orelse continue;
        const v = field(s, "Version: ") orelse return error.BadIndex;
        try list.append(arena, pkg(name, v) orelse return error.BadIndex);
    }
    return list.items;
}

const Fields = struct { filename: []const u8, size: []const u8, sha256: []const u8 };

fn key(arena: std.mem.Allocator, p: Pkg) ![]const u8 {
    return std.fmt.allocPrint(arena, "{s} {s}", .{ p.name, p.version });
}

/// The index's stanzas by `<name> <version>`; a later stanza replaces an earlier one.
fn indexMap(arena: std.mem.Allocator, index: []const u8) !std.StringHashMapUnmanaged(Fields) {
    var map: std.StringHashMapUnmanaged(Fields) = .empty;
    var stanzas = std.mem.splitSequence(u8, index, "\n\n");
    while (stanzas.next()) |s| {
        const name = field(s, "Package: ") orelse continue;
        const v = field(s, "Version: ") orelse continue;
        const f: Fields = .{
            .filename = field(s, "Filename: ") orelse continue,
            .size = field(s, "Size: ") orelse continue,
            .sha256 = field(s, "SHA256: ") orelse continue,
        };
        try map.put(arena, try key(arena, .{ .name = name, .version = v }), f);
    }
    return map;
}

fn lessThan(_: void, a: Pkg, b: Pkg) bool {
    return switch (std.mem.order(u8, a.name, b.name)) {
        .lt => true,
        .gt => false,
        .eq => std.mem.order(u8, a.version, b.version) == .lt,
    };
}

const Mark = struct { pkg: Pkg, server: bool = false, desktop: bool = false };

/// RL-02: `header`, then an entry for each package of `server` or `desktop` that `netinst`
/// lacks at the same version, sorted by name and version, from the stanza of `index`.
pub fn lock(
    arena: std.mem.Allocator,
    w: *Io.Writer,
    header: []const u8,
    index: []const u8,
    server: []const Pkg,
    desktop: []const Pkg,
    netinst_pkgs: []const Pkg,
) !void {
    var on_netinst: std.StringHashMapUnmanaged(void) = .empty;
    for (netinst_pkgs) |p| try on_netinst.put(arena, try key(arena, p), {});
    var marks: std.StringArrayHashMapUnmanaged(Mark) = .empty;
    for ([_][]const Pkg{ server, desktop }, 0..) |set, i| for (set) |p| {
        const k = try key(arena, p);
        if (on_netinst.contains(k)) continue;
        const g = try marks.getOrPut(arena, k);
        if (!g.found_existing) g.value_ptr.* = .{ .pkg = p };
        if (i == 0) g.value_ptr.server = true else g.value_ptr.desktop = true;
    };
    const pkgs = try arena.alloc(Pkg, marks.count());
    for (marks.values(), pkgs) |m, *p| p.* = m.pkg;
    std.mem.sort(Pkg, pkgs, {}, lessThan);
    const map = try indexMap(arena, index);
    try w.writeAll(header);
    for (pkgs) |p| {
        const k = try key(arena, p);
        const f = map.get(k) orelse return error.NotInIndex;
        const m = marks.get(k).?;
        if (!poollock.validFilename(f.filename, p.name) or !hex64(f.sha256)) return error.BadIndex;
        _ = std.fmt.parseInt(u64, f.size, 10) catch return error.BadIndex;
        try w.print("\nPackage: {s}\nVersion: {s}\nFilename: {s}\nSize: {s}\nSHA256: {s}\n", .{
            p.name, p.version, f.filename, f.size, f.sha256,
        });
        if (m.server != m.desktop)
            try w.print("Edition: {s}\n", .{if (m.server) "server" else "desktop"});
    }
}

/// The header of the pool lock: how it was resolved, the release, its netinst and index.
pub fn lockHeader(w: *Io.Writer, b: base.Base, day: []const u8) !void {
    try w.writeAll(
        \\# SPDX-License-Identifier: Apache-2.0
        \\# Copyright 2026 George Vasilache <george@zethro.pro>
        \\# Pool of 03-installer IN-07 (08-pipeline PB-01), written by `zig build point-release`
        \\# (RL-02): the packages of the edition lists, the boot loader lists and options.list
        \\# that the netinst lacks, with the dependencies they need on a stage-1 system; every
        \\# image carries its edition's entries and those of both in its own package repository,
        \\# and stage 1 installs from it. Resolved per edition and per firmware by apt-get -s
        \\# --no-install-recommends install against an empty dpkg status, with the packages of
        \\# priority required and important, linux-image-amd64 and the lists (Zethro's own
        \\# packages aside); the union of the two firmwares, less the packages of the netinst's
        \\# main and contrib Packages files at the same version. An entry only one edition's
        \\# resolution needs names it in `Edition`.
        \\
    );
    try w.print("# Release: Debian {s}, {s}\n", .{ b.release, b.image.name });
    try w.print("# Index: {s} {s}, InRelease of {s}\n", .{ b.mirror, b.suite, day });
    try w.writeAll("# The index's signature checked with debian-archive-keyring.\n");
}

/// The day of the pin's comment `<release> released YYYY-MM-DD.` in `conf/base.zon`.
pub fn dayOf(base_text: []const u8) ?[10]u8 {
    const word = " released ";
    const at = (std.mem.indexOf(u8, base_text, word) orelse return null) + word.len;
    if (base_text.len < at + 11 or base_text[at + 10] != '.') return null;
    return base_text[at..][0..10].*;
}

/// RL-03: `conf/base.zon` from its template: the fields of `b` but the release's.
pub fn baseText(w: *Io.Writer, b: base.Base, n: New) !void {
    const r = n.release;
    var buf: [128]u8 = undefined;
    const url = try imageUrl(&buf, r);
    try w.writeAll(
        \\// SPDX-License-Identifier: Apache-2.0
        \\// Copyright 2026 George Vasilache <george@zethro.pro>
        \\// The pinned Debian base (02-base sec. 1; 08-pipeline PB-01), validated by
        \\// tools/base.zig, written by `zig build point-release` (08-pipeline RL-03).
        \\.{
        \\    // 02-base sec. 1 Suite: Debian 13 "trixie" (D-01).
        \\
    );
    try w.print("    .suite = \"{s}\",\n", .{b.suite});
    try w.print("    // PB-01: the point release a build tracks; {d}.{d} released {s}.\n", .{
        r.major, r.minor, &n.day,
    });
    try w.print("    .release = \"{d}.{d}\",\n", .{ r.major, r.minor });
    try w.writeAll("    // 02-base sec. 1 Suite: the four components.\n    .components = .{ ");
    for (b.components, 0..) |c, i| try w.print("{s}\"{s}\"", .{ if (i == 0) "" else ", ", c });
    try w.writeAll(" },\n    // 02-base sec. 1 Mirror: the installed system uses " ++
        "deb.debian.org live.\n");
    try w.print("    .mirror = \"{s}\",\n", .{b.mirror});
    try w.writeAll("    // 07-security sec. 3: Debian's security origin, for the installed " ++
        "system's sources.\n");
    try w.print("    .security_mirror = \"{s}\",\n", .{b.security_mirror});
    try w.writeAll("    // 02-base sec. 1 Mirror: builds read a pinned snapshot, so a build is " ++
        "repeatable.\n");
    try w.print("    .snapshot_mirror = \"{s}\",\n", .{b.snapshot_mirror});
    try w.print("    // First snapshot that holds {d}.{d}.\n", .{ r.major, r.minor });
    try w.print("    .snapshot = \"{s}\",\n", .{&n.snapshot});
    try w.print(
        \\    // 03-installer sec. 1, 08-pipeline PB-05: the netinst of the point release, fetched
        \\    // once; SHA-256 from Debian's signed SHA256SUMS of {d}.{d}.{d}.
        \\    .image = .{{
        \\        .name = "debian-{d}.{d}.{d}-amd64-netinst.iso",
        \\        .sha256 = "{s}",
        \\        .url = "{s}",
        \\    }},
        \\}}
        \\
    , .{ r.major, r.minor, r.patch, r.major, r.minor, r.patch, n.sha256, url });
}

/// PB-05: the address of the index file apt stored as `name` in its lists, from `mirror`;
/// null for a file of another host.
pub fn listUrl(arena: std.mem.Allocator, mirror: []const u8, name: []const u8) !?[]const u8 {
    const scheme = "https://";
    if (!std.mem.startsWith(u8, mirror, scheme)) return null;
    const stem = try std.mem.replaceOwned(u8, arena, mirror[scheme.len..], "/", "_");
    const head = try std.fmt.allocPrint(arena, "{s}_dists_", .{stem});
    if (!std.mem.startsWith(u8, name, head)) return null;
    const rest = try std.mem.replaceOwned(u8, arena, name[head.len..], "_", "/");
    return try std.fmt.allocPrint(arena, "{s}/dists/{s}", .{ mirror, rest });
}

pub const Firmware = enum { uefi, bios };

/// RL-02: the lists one resolution installs: the edition's, `server.list` first where the
/// desktop's includes it (02-base PL-02), the firmware's, then `options.list`.
pub fn listFiles(e: pkglist.Edition, fw: Firmware) [4][]const u8 {
    const firmware = switch (fw) {
        .uefi => "uefi.list",
        .bios => "bios.list",
    };
    return switch (e) {
        .server => .{ "server.list", "server-only.list", firmware, "options.list" },
        .desktop => .{ "server.list", "desktop.list", firmware, "options.list" },
    };
}

/// RL-03: the branch of a point release, `dev/point-M.m`.
pub fn branch(buf: []u8, r: Release) ![]const u8 {
    return std.fmt.bufPrint(buf, "dev/point-{d}.{d}", .{ r.major, r.minor });
}

/// RL-03: the commit message, with the trailer of docs/PROCESS.md.
pub fn message(buf: []u8, r: Release) ![]const u8 {
    return std.fmt.bufPrint(buf, "point-release: Debian {d}.{d}.{d}\n\n" ++
        "conf/base.zon, conf/packages/pool.lock and the version's patch number, written by\n" ++
        "zig build point-release (08-pipeline RL-01 to RL-03).\n\nAuthored-By: Geo & team\n", .{
        r.major, r.minor, r.patch,
    });
}

test {
    _ = @import("point_test.zig");
}
