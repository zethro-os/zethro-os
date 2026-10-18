// SPDX-License-Identifier: BSD-2-Clause
//! Step 2 `apt` of 03-installer sec. 3 (IN-02, IN-07, ST-05, ST-08; 02-base PK-02, PK-03):
//! Recommends off, then the edition's lists and the running firmware's boot loader list
//! installed, from the pool of IN-07 checked against its lock and from the configured
//! sources when they answer; packages a previous run recorded and the lists no longer name
//! are purged. Without the network, what neither the system nor the pool holds is recorded
//! in `/var/lib/zethro/pending.list` and the next run tries again (ST-05).
//!
//! The `zethro` repository and its key arrive with D07.1 (decision of D02.1); packages this
//! repository builds are skipped until their increments, as the image builder skips them.
//!
//! Invariants: no pool file is given to apt before every file of the lock matched its
//! SHA-256 (SC-03); package names come from the compiled-in lists or the lock, both
//! validated (SC-02); apt runs by argument vector without a terminal (SC-05).

const std = @import("std");
const step = @import("../step.zig");
const pkglist = @import("../../pkglist.zig");
const poollock = @import("../../poollock.zig");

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

fn aptConfig(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "apt-config", "-c", candidate, "dump" });
}

pub const step_def: step.Step = .{ .name = "apt", .check = check, .apply = apply };

/// The packages of the edition's lists and the firmware's boot loader list, in list order,
/// without this repository's own packages.
pub fn names(c: *step.Ctx) ![]const []const u8 {
    _ = c;
    return error.NotImplemented;
}

/// True when Recommends are off, every listed package is installed, the record matches the
/// lists, and nothing is pending.
pub fn check(c: *step.Ctx) !bool {
    _ = c;
    return error.NotImplemented;
}

pub fn apply(c: *step.Ctx) !void {
    _ = c;
    return error.NotImplemented;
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

test "names: the edition's lists and the firmware's boot loader, without zethro-*" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.firmware = .uefi;
    const n = try names(&t.ctx);
    var has_shim = false;
    var has_fail2ban = false;
    for (n) |x| {
        try testing.expect(!std.mem.startsWith(u8, x, "zethro-"));
        try testing.expect(!std.mem.eql(u8, x, "grub-pc"));
        has_shim = has_shim or std.mem.eql(u8, x, "shim-signed");
        has_fail2ban = has_fail2ban or std.mem.eql(u8, x, "fail2ban");
    }
    try testing.expect(has_shim and has_fail2ban);
    t.ctx.edition = .desktop;
    t.ctx.firmware = .bios;
    for (try names(&t.ctx)) |x| try testing.expect(!std.mem.eql(u8, x, "fail2ban"));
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
    try testing.expect(std.mem.indexOf(u8, call, " netplan.io ") != null);
    const deb = "/" ++ pool_dir ++ "/netplan.io_1.1.2-7_amd64.deb";
    try testing.expect(std.mem.indexOf(u8, call, deb) != null);
    try testing.expect(std.mem.indexOf(u8, call, "/systemd_257.13-1~deb13u1_amd64.deb") != null);
    try testing.expect(try t.ctx.read(pending) == null);
    try testing.expect(try t.ctx.read(record) != null);
    try testing.expect(try step.current(&t.ctx, recommends));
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
    try apply(&t.ctx);
    try testing.expect(t.fake.called("apt-get purge -y ifupdown"));
}
