// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Step 2 `apt` of 03-installer sec. 3 (IN-02, IN-07, ST-05, ST-08; 02-base PK-02, PK-03):
//! Recommends off and the debconf answers given (07-security HD-12), then the edition's lists and
//! the running firmware's boot loader list installed, from the pool of IN-07 checked against its
//! lock and from the configured sources when they answer; packages a previous run recorded and the
//! lists no longer name are purged. Nothing is removed silently (ST-12): installs run with
//! `--no-remove`, and a purge runs only when its simulation removes exactly the packages it names.
//! Without the network, what neither the system nor the pool holds is recorded in
//! `/var/lib/zethro/pending.list` and the next run tries again (ST-05). A listed `zethro-*`
//! package the system lacks comes from the zethro source the updater reached (ST-19).
//!
//! Invariants: no pool file is given to apt before every file of the lock matched its
//! SHA-256 (SC-03); package names come from the compiled-in lists or the lock, both
//! validated (SC-02); apt runs by argument vector without a terminal (SC-05).

const std = @import("std");
const step = @import("../step.zig");
const pkglist = @import("../../pkglist.zig");
const poollock = @import("../../poollock.zig");
const sha256 = @import("../../sha256.zig");
const choices = @import("../choices.zig");

pub const pool_dir = "var/lib/zethro/pool";
pub const record = "var/lib/zethro/packages.list";
pub const pending = "var/lib/zethro/pending.list";

/// PK-03, the first managed file of ST-09.
pub const recommends: step.Managed = .{
    .path = "etc/apt/apt.conf.d/50-zethro-recommends",
    .rule = "PK-03",
    .body = step.body(@embedFile("conf_apt_recommends")),
    .validate = aptConfig,
};

/// 07-security HD-12: the debconf answers, given before anything is installed, since a
/// package's config script prefers its own file to the answer once the file exists.
pub const selections: step.Managed = .{
    .path = "etc/zethro/debconf-selections",
    .rule = "HD-12",
    .body = step.body(@embedFile("conf_debconf")),
    .validate = debconfCheck,
};

fn debconfCheck(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "debconf-set-selections", "--checkonly", candidate });
}

fn aptConfig(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "apt-config", "-c", candidate, "dump" });
}

pub const step_def: step.Step = .{ .name = "apt", .check = check, .apply = apply };

/// The packages of the edition's lists and the firmware's boot loader list, in list order,
/// without this repository's own packages; then those of the chosen options (PK-06).
pub fn names(c: *step.Ctx) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    try listed(c, &out, false);
    try out.appendSlice(c.arena, try choices.packages(c.arena, try choices.read(c)));
    return out.items;
}

/// ST-19: this repository's own packages the lists name, `zethro-*`, in list order.
pub fn zethroNames(c: *step.Ctx) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    try listed(c, &out, true);
    return out.items;
}

/// The list entries, Zethro's own (`zethro`) or the others.
fn listed(c: *step.Ctx, out: *std.ArrayList([]const u8), zethro: bool) !void {
    var files: std.ArrayList([]const u8) = .empty;
    const edition = std.meta.stringToEnum(pkglist.Edition, @tagName(c.edition)).?;
    try files.appendSlice(c.arena, pkglist.listsOf(edition));
    try files.append(c.arena, if (c.firmware == .uefi) "uefi.list" else "bios.list");
    var i: usize = 0;
    while (i < files.items.len) : (i += 1) {
        var line_no: usize = 0;
        const list = try pkglist.parse(c.arena, try listText(files.items[i]), &line_no);
        if (list.includes_server) try files.append(c.arena, "server.list");
        for (list.entries) |e| {
            const own = std.mem.startsWith(u8, e.name, "zethro-");
            if (own == zethro) try out.append(c.arena, e.name);
        }
    }
}

/// The lists compiled in (ST-08), by their file names.
const lists = [_]struct { []const u8, []const u8 }{
    .{ "server.list", @embedFile("list_server") },
    .{ "server-only.list", @embedFile("list_server_only") },
    .{ "desktop.list", @embedFile("list_desktop") },
    .{ "uefi.list", @embedFile("list_uefi") },
    .{ "bios.list", @embedFile("list_bios") },
};

fn listText(name: []const u8) ![]const u8 {
    for (lists) |l| if (std.mem.eql(u8, l[0], name)) return l[1];
    return error.UnknownList;
}

/// Installed packages and their versions, from dpkg's database.
pub fn installedPackages(c: *step.Ctx) !std.StringHashMapUnmanaged([]const u8) {
    const fmt = "-f=${Package} ${Version} ${db:Status-Status}\\n";
    const out = try c.must(&.{ "dpkg-query", "-W", fmt });
    var have: std.StringHashMapUnmanaged([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, out.stdout, '\n');
    while (it.next()) |line| {
        var f = std.mem.splitScalar(u8, line, ' ');
        const name = f.next() orelse continue;
        const version = f.next() orelse continue;
        const status = f.next() orelse continue;
        if (std.mem.eql(u8, status, "installed")) try have.put(c.arena, name, version);
    }
    return have;
}

fn recordText(c: *step.Ctx, want: []const []const u8) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(c.arena);
    for (want) |n| try out.writer.print("{s}\n", .{n});
    return out.written();
}

/// True when Recommends are off, every listed package is installed, the record matches the
/// lists, and nothing is pending.
pub fn check(c: *step.Ctx) !bool {
    if (!try step.current(c, recommends)) return false;
    if (!try step.current(c, selections)) return false;
    if (try c.read(pending) != null) return false;
    const want = try names(c);
    const have = try installedPackages(c);
    for (want) |n| if (!have.contains(n)) return false;
    for (try zethroNames(c)) |n| if (!have.contains(n)) return false;
    const rec = try c.read(record) orelse return false;
    return std.mem.eql(u8, rec, try recordText(c, want));
}

/// ST-20: while apt installs, no maintainer script starts the greeter before stage 2 ends.
pub const policy_path = "usr/sbin/policy-rc.d";
pub const policy_text = "#!/bin/sh\n# Written by zethro-setup, rule ST-20, for its apt step.\n" ++
    "case \"$1\" in\n\tlightdm | display-manager) exit 101 ;;\nesac\nexit 0\n";

/// Writes the guard unless a policy file is there; true when it did, and then the caller
/// removes it.
fn guard(c: *step.Ctx) !bool {
    if (try c.read(policy_path) != null) return false;
    try step.writeAtomic(c, policy_path, policy_text, 0o755, null);
    return true;
}

pub fn apply(c: *step.Ctx) !void {
    const armed = try guard(c);
    defer if (armed) c.root.deleteFile(c.io, policy_path) catch {};
    if (!try step.current(c, recommends)) try step.install(c, recommends);
    if (!try step.current(c, selections)) try step.install(c, selections);
    _ = try c.must(&.{ "debconf-set-selections", try c.abs(selections.path) });
    const want = try names(c);
    const have = try installedPackages(c);
    const local = try poolFiles(c, &have);
    const online = (try c.run(&.{ "apt-get", "update" })).ok;
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(c.arena, &.{
        "apt-get",     "install", "-y",                              "--no-install-recommends",
        // ST-12: an install apt could only complete by removing a package fails instead.
        "--no-remove", "-o",      "Dpkg::Options::=--force-confold",
    });
    const fixed = argv.items.len;
    var later: std.ArrayList([]const u8) = .empty;
    for (want) |n| {
        if (have.contains(n)) continue;
        const list = if (online or local.names.contains(n)) &argv else &later;
        try list.append(c.arena, n);
    }
    // ST-19: a newly listed Zethro package, from the zethro source the updater just reached.
    for (try zethroNames(c)) |n| if (!have.contains(n)) try argv.append(c.arena, n);
    try argv.appendSlice(c.arena, local.debs);
    if (argv.items.len > fixed) _ = try c.must(argv.items);
    try purge(c, want, &have);
    try step.writeAtomic(c, record, try recordText(c, want), 0o644, null);
    if (later.items.len == 0) {
        c.root.deleteFile(c.io, pending) catch |err| if (err != error.FileNotFound) return err;
    } else try step.writeAtomic(c, pending, try recordText(c, later.items), 0o644, null);
}

const Pool = struct {
    /// Packages the pool holds.
    names: std.StringHashMapUnmanaged(void) = .empty,
    /// Absolute paths of the pool files newer than what is installed.
    debs: []const []const u8 = &.{},
};

/// The pool of IN-07 when present: every file checked against the lock first (SC-03), then
/// the files apt should take: packages not installed, or installed at an older version.
fn poolFiles(c: *step.Ctx, have: *const std.StringHashMapUnmanaged([]const u8)) !Pool {
    const text = try c.read(pool_dir ++ "/pool.lock") orelse return .{};
    var line_no: usize = 0;
    const lock = try poollock.parse(c.arena, text, &line_no);
    for (lock.entries) |e| {
        const path = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ pool_dir, e.basename() });
        if (!try sha256.matches(c.arena, c.io, c.root, path, e.sha256)) return error.PoolChecksum;
    }
    var p: Pool = .{};
    var debs: std.ArrayList([]const u8) = .empty;
    for (lock.entries) |e| {
        try p.names.put(c.arena, e.package, {});
        if (have.get(e.package)) |v| {
            if (std.mem.eql(u8, v, e.version)) continue;
            const older = try c.run(&.{ "dpkg", "--compare-versions", v, "lt", e.version });
            if (!older.ok) continue;
        }
        const rel = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ pool_dir, e.basename() });
        try debs.append(c.arena, try c.abs(rel));
    }
    p.debs = debs.items;
    return p;
}

/// Purges what the previous run's record names, the lists no longer do, and is installed;
/// a simulation first, and nothing purged when apt would remove a package not named (ST-12).
fn purge(
    c: *step.Ctx,
    want: []const []const u8,
    have: *const std.StringHashMapUnmanaged([]const u8),
) !void {
    const old = try c.read(record) orelse return;
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(c.arena, &.{ "apt-get", "purge", "-y" });
    var it = std.mem.splitScalar(u8, old, '\n');
    outer: while (it.next()) |name| {
        if (!pkglist.validName(name) or !have.contains(name)) continue;
        for (want) |w| if (std.mem.eql(u8, w, name)) continue :outer;
        try argv.append(c.arena, name);
    }
    if (argv.items.len == 3) return;
    const named = argv.items[3..];
    const sim = try c.must(try std.mem.concat(c.arena, []const u8, &.{
        &.{ "apt-get", "-s", "purge" }, named,
    }));
    var lines = std.mem.splitScalar(u8, sim.stdout, '\n');
    while (lines.next()) |line| {
        const purg = std.mem.startsWith(u8, line, "Purg ");
        if (!purg and !std.mem.startsWith(u8, line, "Remv ")) continue;
        var f = std.mem.tokenizeScalar(u8, line[5..], ' ');
        const name = f.next() orelse continue;
        for (named) |n| {
            if (std.mem.eql(u8, n, name)) break;
        } else return error.UnexpectedRemoval;
    }
    _ = try c.must(argv.items);
}

const testing = std.testing;
const fake = @import("../fake.zig");

const lock_text =
    \\Package: netplan.io
    \\Version: 1.1.2-7
    \\Filename: pool/main/n/netplan.io/netplan.io_1.1.2-7_amd64.deb
    \\Size: 3
    \\SHA256: ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
    \\
    \\Package: systemd
    \\Version: 257.13-1~deb13u1
    \\Filename: pool/main/s/systemd/systemd_257.13-1~deb13u1_amd64.deb
    \\Size: 3
    \\SHA256: ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
    \\
;

/// A system where every listed package is installed except `missing`, at version 1;
/// systemd at the base image's version.
fn installed(t: *fake.Root, missing: []const []const u8) !void {
    var out: std.Io.Writer.Allocating = .init(t.ctx.arena);
    outer: for (try names(&t.ctx)) |n| {
        for (missing) |m| if (std.mem.eql(u8, n, m)) continue :outer;
        if (std.mem.eql(u8, n, "systemd")) continue;
        try out.writer.print("{s} 1 installed\n", .{n});
    }
    for (try zethroNames(&t.ctx)) |n| try out.writer.print("{s} 1 installed\n", .{n});
    try out.writer.writeAll("systemd 257.7-1 installed\nifupdown 0.8 installed\n");
    try t.fake.on("dpkg-query", .{ .ok = true, .stdout = out.written(), .stderr = "" });
    try t.fake.on("dpkg --compare-versions 257.7-1 lt 257.13-1~deb13u1", .{
        .ok = true,
        .stdout = "",
        .stderr = "",
    });
}

/// The pool on the installed system: two files whose content is "abc" (the lock's digest).
fn pool(t: *fake.Root) !void {
    try t.write(pool_dir ++ "/pool.lock", lock_text);
    try t.write(pool_dir ++ "/netplan.io_1.1.2-7_amd64.deb", "abc");
    try t.write(pool_dir ++ "/systemd_257.13-1~deb13u1_amd64.deb", "abc");
}

test "apply installs the missing packages and the newer pool files, offline" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installed(t, &.{"netplan.io"});
    try pool(t);
    try t.fake.on("apt-get update", .{ .ok = false, .stdout = "", .stderr = "offline" });
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    var install: ?[]const u8 = null;
    for (t.fake.calls.items) |call| {
        if (std.mem.startsWith(u8, call, "apt-get install")) install = call;
    }
    const call = install.?;
    try testing.expect(std.mem.indexOf(u8, call, "--no-install-recommends") != null);
    // ST-12: an install that would remove a package fails instead.
    try testing.expect(std.mem.indexOf(u8, call, " --no-remove ") != null);
    try testing.expect(std.mem.indexOf(u8, call, " netplan.io ") != null);
    const deb = "/" ++ pool_dir ++ "/netplan.io_1.1.2-7_amd64.deb";
    try testing.expect(std.mem.indexOf(u8, call, deb) != null);
    try testing.expect(std.mem.indexOf(u8, call, "/systemd_257.13-1~deb13u1_amd64.deb") != null);
    try testing.expect(try t.ctx.read(pending) == null);
    try testing.expect(try t.ctx.read(record) != null);
    try testing.expect(try step.current(&t.ctx, recommends));
    // 07 HD-12: the answers validated, then given to debconf before apt installs.
    try testing.expect(try step.current(&t.ctx, selections));
    try testing.expect(t.fake.called("debconf-set-selections --checkonly "));
    var given: ?usize = null;
    var installs: ?usize = null;
    for (t.fake.calls.items, 0..) |c, i| {
        const want = "debconf-set-selections /";
        if (given == null and std.mem.startsWith(u8, c, want)) given = i;
        if (installs == null and std.mem.startsWith(u8, c, "apt-get install")) installs = i;
    }
    try testing.expect(given.? < installs.?);
}

test "a pool file that does not match its lock stops the step before apt installs" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installed(t, &.{"netplan.io"});
    try pool(t);
    try t.write(pool_dir ++ "/systemd_257.13-1~deb13u1_amd64.deb", "abd");
    try testing.expectError(error.PoolChecksum, apply(&t.ctx));
    try testing.expect(!t.fake.called("apt-get install"));
}

test "offline without the pool: the rest is pending, the next run tries again" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installed(t, &.{ "netplan.io", "nmap" });
    try t.fake.on("apt-get update", .{ .ok = false, .stdout = "", .stderr = "offline" });
    try apply(&t.ctx);
    try testing.expect(!t.fake.called("apt-get install"));
    const p = (try t.ctx.read(pending)).?;
    try testing.expect(std.mem.indexOf(u8, p, "netplan.io\n") != null);
    try testing.expect(std.mem.indexOf(u8, p, "nmap\n") != null);
    try testing.expect(!try check(&t.ctx));
}

test "check holds on a finished system; a second apply would change nothing" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installed(t, &.{});
    try apply(&t.ctx);
    try testing.expect(try check(&t.ctx));
}

test "packages the record names and the lists no longer do are purged" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installed(t, &.{});
    try t.write(record, "ifupdown\ncurl\n");
    try t.fake.answer("apt-get -s purge", "Purg ifupdown [0.8]\n");
    try apply(&t.ctx);
    try testing.expect(t.fake.called("apt-get -s purge ifupdown"));
    try testing.expect(t.fake.called("apt-get purge -y ifupdown"));
}

test "an install apt would only do by removing a package stops the step, nothing recorded" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installed(t, &.{"netplan.io"});
    try pool(t);
    try t.fake.on("apt-get update", .{ .ok = false, .stdout = "", .stderr = "offline" });
    try t.fake.refuse("apt-get install", "E: Packages need to be removed but remove is disabled.");
    try testing.expectError(error.CommandFailed, apply(&t.ctx));
    try testing.expect(try t.ctx.read(record) == null);
}

test "a purge that would also remove a package it does not name stops before it runs (ST-12)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installed(t, &.{});
    try t.write(record, "ifupdown\n");
    try t.fake.answer("apt-get -s purge", "Purg ifupdown [0.8]\nRemv ifupdown-extra [1]\n");
    try testing.expectError(error.UnexpectedRemoval, apply(&t.ctx));
    try testing.expect(!t.fake.called("apt-get purge -y"));
}

test {
    _ = @import("apt_zethro_test.zig");
}
