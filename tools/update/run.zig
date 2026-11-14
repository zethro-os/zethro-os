// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `zethro-update` (08-pipeline sec. 4, ZU-01 to ZU-07): the repository verified before
//! anything is installed, the change list, the installed Zethro versions kept, the upgrade,
//! `zethro-setup`, the doctor, the release; and the undo of the Zethro part.
//!
//! Invariants: the update installs nothing before the `zethro` source names its key and its
//! `InRelease` was fetched and verified (SC-03, R-SEC-08), and the undo installs from apt's
//! lists as they are, under apt's own verification; nothing is removed (ST-12); every
//! name and version given to apt passed an allow-list (SC-02); apt runs by argument vector
//! (SC-05); `previous` and the release file are written atomically (SC-11).

const std = @import("std");
const Io = std.Io;
const step = @import("../setup/step.zig");
const pkglist = @import("../pkglist.zig");
const keyring = @import("../keyring.zig");

pub const previous_path = "var/lib/zethro/update/previous";
pub const release_path = "etc/zethro/release";

pub const Mode = enum { update, undo, help };

pub const usage = "usage: zethro-update [--undo | --help]\n";

/// ZU-01: no argument updates, `--undo` undoes, `--help` prints the usage (05 DV-03);
/// anything else is null.
pub fn mode(argv: []const []const u8) ?Mode {
    if (argv.len == 0) return .update;
    if (argv.len == 1 and std.mem.eql(u8, argv[0], "--undo")) return .undo;
    if (argv.len == 1 and std.mem.eql(u8, argv[0], "--help")) return .help;
    return null;
}

pub const RepoState = enum { verified, unverified, unreached };

fn aboutSignature(line: []const u8) bool {
    const words = [_][]const u8{
        "NO_PUBKEY", "not signed", "signature", "GPG error", "OpenPGP", "EXPKEYSIG", "BADSIG",
    };
    for (words) |s| if (std.mem.indexOf(u8, line, s) != null) return true;
    return false;
}

/// ZU-02: apt's lines for the zethro repository `uri` and the indented lines under its
/// `Err:`: a line about the signature or the key is not verified; an `Err:` without one, or
/// no `InRelease` fetched, is unreachable.
pub fn repoState(text: []const u8, uri: []const u8) RepoState {
    var fetched = false;
    var err = false;
    var sig = false;
    var in_err = false;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (in_err and std.mem.startsWith(u8, line, "  ")) {
            sig = sig or aboutSignature(line);
            continue;
        }
        in_err = false;
        if (std.mem.indexOf(u8, line, uri) == null) continue;
        if (std.mem.startsWith(u8, line, "Err:")) {
            err = true;
            in_err = true;
        }
        sig = sig or aboutSignature(line);
        const get = std.mem.startsWith(u8, line, "Get:") or std.mem.startsWith(u8, line, "Hit:");
        if (get and std.mem.indexOf(u8, line, "zethro InRelease") != null) fetched = true;
    }
    if (sig) return .unverified;
    if (err or !fetched) return .unreached;
    return .verified;
}

pub const Change = struct { name: []const u8, old: []const u8, new: []const u8 };
pub const Changes = struct { list: []Change, removes: bool };

/// ZU-03: the `Inst` lines of `apt-get -s full-upgrade`, and whether a `Remv` line is there.
pub fn changes(gpa: std.mem.Allocator, sim: []const u8) !Changes {
    var list: std.ArrayList(Change) = .empty;
    errdefer list.deinit(gpa);
    var removes = false;
    var lines = std.mem.splitScalar(u8, sim, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "Remv ")) removes = true;
        if (!std.mem.startsWith(u8, line, "Inst ")) continue;
        var words = std.mem.tokenizeScalar(u8, line[5..], ' ');
        const name = words.next() orelse continue;
        var old: []const u8 = "none";
        var next = words.next() orelse continue;
        if (next[0] == '[') {
            old = std.mem.trim(u8, next, "[]");
            next = words.next() orelse continue;
        }
        const new = std.mem.trimStart(u8, next, "(");
        try list.append(gpa, .{ .name = name, .old = old, .new = new });
    }
    return .{ .list = try list.toOwnedSlice(gpa), .removes = removes };
}

const Installed = struct { name: []const u8, version: []const u8 };

/// The installed `zethro-*` packages with their versions, names and versions checked.
fn installed(c: *step.Ctx) ![]const Installed {
    const q = "${db:Status-Abbrev} ${Package} ${Version}\\n";
    const out = try c.must(&.{ "dpkg-query", "-W", "-f", q, "zethro-*" });
    var list: std.ArrayList(Installed) = .empty;
    var lines = std.mem.splitScalar(u8, out.stdout, '\n');
    while (lines.next()) |line| {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const st = words.next() orelse continue;
        if (!std.mem.eql(u8, st, "ii")) continue;
        const name = words.next() orelse continue;
        const version = words.next() orelse continue;
        if (!pkglist.validName(name) or !pkglist.validVersion(version)) return error.BadQuery;
        try list.append(c.arena, .{ .name = name, .version = version });
    }
    return list.items;
}

fn say(w: *Io.Writer, comptime f: []const u8, a: anytype) !void {
    try w.print("zethro-update: " ++ f ++ "\n", a);
}

/// ZU-05: the error lines of a failed apt command, escaped (SC-04).
fn aptErrors(w: *Io.Writer, out: step.Output) !void {
    for ([_][]const u8{ out.stderr, out.stdout }) |text| {
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |line| {
            if (!std.mem.startsWith(u8, line, "E: ") and !std.mem.startsWith(u8, line, "dpkg: "))
                continue;
            try say(w, "apt: {f}", .{std.ascii.hexEscape(line, .upper)});
        }
    }
}

fn fail(w: *Io.Writer, comptime f: []const u8, a: anytype) !u8 {
    try say(w, "FAIL " ++ f, a);
    return 1;
}

/// Why the update stops before anything is installed, and its exit status (ZU-01).
const Fault = struct { why: []const u8, code: u8, line: bool = false };

/// ZU-02: the `zethro` source names its key, and apt fetched and verified its `InRelease`;
/// a Debian source that did not answer is reported. Null when verified.
fn verify(c: *step.Ctx, w: *Io.Writer) !?Fault {
    const src = try c.read(keyring.sources_path) orelse
        return .{ .why = "no zethro source", .code = 1 };
    if (std.mem.indexOf(u8, src, "\nSigned-By: /" ++ keyring.key_path ++ "\n") == null)
        return .{ .why = "the zethro source does not name its key", .code = 1 };
    const uri_line = std.mem.indexOf(u8, src, "URIs: ") orelse
        return .{ .why = "the zethro source has no URI", .code = 1 };
    const uri_end = std.mem.indexOfScalarPos(u8, src, uri_line, '\n') orelse src.len;
    const uri = std.mem.trimEnd(u8, src[uri_line + "URIs: ".len .. uri_end], "/");
    const out = try c.run(&.{ "apt-get", "update" });
    const text = try std.mem.concat(c.arena, u8, &.{ out.stdout, out.stderr });
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const debian = std.mem.indexOf(u8, line, uri) == null;
        if (!debian or !std.mem.startsWith(u8, line, "Err:")) continue;
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        _ = words.next();
        try say(w, "{s} unreachable", .{words.next() orelse "a source"});
    }
    const state = repoState(text, uri);
    // apt's own failure is one of a source refused, not of one that did not answer.
    if (state == .verified and !out.ok) {
        try aptErrors(w, out);
        return .{ .why = "apt-get update", .code = 1 };
    }
    return switch (state) {
        .verified => null,
        .unverified => .{
            .why = "the zethro repository is not verified; nothing installed",
            .code = 1,
            .line = true,
        },
        .unreached => .{
            .why = "the zethro repository is unreachable; nothing installed",
            .code = 4,
            .line = true,
        },
    };
}

/// A fault's line, then its status: the repository's states as ZU-02 words them.
fn stop(w: *Io.Writer, f: Fault) !u8 {
    if (f.line) try say(w, "{s}", .{f.why}) else _ = try fail(w, "{s}", .{f.why});
    return f.code;
}

/// ZU-05, ZU-06: setup, the doctor, the release of the installed `zethro-setup`; after an
/// upgrade its changes again, the release's changelog entry (ZU-03), before `done`.
fn finish(c: *step.Ctx, w: *Io.Writer, entry: []const Change) !u8 {
    if (!(try c.run(&.{"/usr/sbin/zethro-setup"})).ok) return fail(w, "zethro-setup", .{});
    const doctor = try c.run(&.{"/usr/bin/zethro-doctor"});
    try w.writeAll(doctor.stdout);
    const v = try c.must(&.{ "dpkg-query", "-W", "-f", "${Version}", "zethro-setup" });
    const version = std.mem.trim(u8, v.stdout, " \n");
    if (!pkglist.validVersion(version)) return error.BadQuery;
    const line = try std.fmt.allocPrint(c.arena, "{s}\n", .{version});
    try step.writeAtomic(c, release_path, line, 0o644, null);
    // ZU-08: the upgraded files on disk before `done`, for a reset or a power loss after it.
    _ = try c.must(&.{"sync"});
    // The doctor exits 2 on warnings only: reported above, not a failed update.
    if (!doctor.ok and doctor.code != 2) return fail(w, "the doctor reports failures", .{});
    for (entry) |x| try say(w, "{s} {s} -> {s}", .{ x.name, x.old, x.new });
    try say(w, "done, release {s}", .{version});
    return 0;
}

fn lessThan(_: void, a: Change, b: Change) bool {
    return std.mem.lessThan(u8, a.name, b.name);
}

fn update(c: *step.Ctx, w: *Io.Writer) !u8 {
    const have = try installed(c);
    var current: []const u8 = "unknown";
    for (have) |p| if (std.mem.eql(u8, p.name, "zethro-setup")) {
        current = p.version;
    };
    if (try c.read(release_path)) |r| current = std.mem.trim(u8, r, " \n");
    try say(w, "release {s}", .{current});
    if (try verify(c, w)) |f| return stop(w, f);
    try say(w, "zethro source verified", .{});
    const sim = try c.must(&.{ "apt-get", "-s", "full-upgrade" });
    const ch = try changes(c.arena, sim.stdout);
    if (ch.removes) return fail(w, "the upgrade would remove a package", .{});
    if (ch.list.len == 0) {
        try say(w, "no change", .{});
        return 0;
    }
    std.mem.sort(Change, ch.list, {}, lessThan);
    for (ch.list) |x| try say(w, "{s} {s} -> {s}", .{ x.name, x.old, x.new });
    // ZU-04: what is installed now, for the undo.
    var prev: Io.Writer.Allocating = .init(c.arena);
    for (have) |p| try prev.writer.print("{s} {s}\n", .{ p.name, p.version });
    try step.writeAtomic(c, previous_path, prev.written(), 0o644, null);
    const upgrade = [_][]const u8{
        "apt-get", "full-upgrade", "-y", "-o", "Dpkg::Options::=--force-confold",
    };
    const up = try c.run(&upgrade);
    if (!up.ok) {
        try aptErrors(w, up);
        return fail(w, "apt-get full-upgrade", .{});
    }
    return finish(c, w, ch.list);
}

fn undo(c: *step.Ctx, w: *Io.Writer) !u8 {
    const text = try c.read(previous_path) orelse {
        try say(w, "nothing to undo", .{});
        return 0;
    };
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(c.arena, &.{
        "apt-get", "install", "-y", "--allow-downgrades", "-o", "Dpkg::Options::=--force-confold",
    });
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const name = words.next() orelse continue;
        const version = words.next() orelse return fail(w, "{s}: a bad line", .{previous_path});
        if (words.next() != null or !pkglist.validName(name) or !pkglist.validVersion(version))
            return fail(w, "{s}: a bad line", .{previous_path});
        try argv.append(c.arena, try std.fmt.allocPrint(c.arena, "{s}={s}", .{ name, version }));
        try say(w, "undo: {s} {s}", .{ name, version });
    }
    const in = try c.run(argv.items);
    if (!in.ok) {
        try aptErrors(w, in);
        return fail(w, "apt-get install", .{});
    }
    const code = try finish(c, w, &.{});
    if (code == 0) try c.root.deleteFile(c.io, previous_path);
    return code;
}

/// ZU-01: one run; 0 when done and the doctor passes, 1 otherwise.
pub fn main(c: *step.Ctx, w: *Io.Writer, m: Mode) !u8 {
    return switch (m) {
        .update => update(c, w),
        .help => {
            try w.writeAll(usage);
            return 0;
        },
        .undo => undo(c, w),
    };
}

test {
    _ = @import("run_test.zig");
}
