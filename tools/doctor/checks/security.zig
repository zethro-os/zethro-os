// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Doctor checks of the security baseline so far (07-security, 09-testing sec. 5): R-SEC-01,
//! the loaded ruleset equals the managed file with its local files, loaded in an empty
//! network namespace and listed the same way, and no other firewall tool is installed
//! (FW-03); R-SEC-03, zethro-update the only updater (UP-01); R-SEC-05, every socket that
//! listens on a non-loopback address is SSH or a DHCP client of systemd-networkd.

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;
const sec_step = @import("../../setup/steps/security.zig");

pub fn firewall(c: *step.Ctx, r: *Report) !void {
    const id = "R-SEC-01";
    const before = r.count(.fail);
    const files = [_]step.Managed{ sec_step.nftables, sec_step.unit_dropin };
    for (files) |m| if (!try step.current(c, m))
        try r.add(.fail, id, "/{s} differs from 07-security sec. 2", .{m.path});
    const loaded = try c.run(&.{ "nft", "-s", "list", "ruleset" });
    // FW-03: the managed ruleset loaded and listed in an empty network namespace.
    const in_namespace = [_][]const u8{
        "unshare", "--net", "/usr/sbin/zethro-doctor", "--list-managed-ruleset",
    };
    const expected = try c.run(&in_namespace);
    if (!loaded.ok or !expected.ok) {
        try r.add(.fail, id, "ruleset cannot be listed", .{});
    } else if (!std.mem.eql(u8, loaded.stdout, expected.stdout))
        try r.add(.fail, id, "loaded ruleset differs from the managed and local files", .{});
    for ([_][]const u8{ "ufw", "firewalld" }) |tool| {
        const out = try c.run(&.{ "dpkg-query", "-W", "-f=${db:Status-Status}", tool });
        if (out.ok and std.mem.eql(u8, out.stdout, "installed"))
            try r.add(.fail, id, "{s} is installed (FW-03)", .{tool});
    }
    if (r.count(.fail) == before) try r.add(.ok, id, "ruleset as managed; no other firewall", .{});
}

pub fn updates(c: *step.Ctx, r: *Report) !void {
    const id = "R-SEC-03";
    const before = r.count(.fail);
    if (!try step.current(c, sec_step.needrestart))
        try r.add(.fail, id, "/{s} differs from 07-security sec. 3", .{sec_step.needrestart.path});
    // UP-01: zethro-update is the only updater; unattended-upgrades is gone and apt's two
    // timers are masked.
    const query = [_][]const u8{ "dpkg-query", "-W", "-f=${db:Status-Status}" };
    const pkg = try c.run(&(query ++ [_][]const u8{"unattended-upgrades"}));
    if (pkg.ok and std.mem.eql(u8, pkg.stdout, "installed"))
        try r.add(.fail, id, "unattended-upgrades is installed (UP-01)", .{});
    for ([_][]const u8{ "apt-daily.timer", "apt-daily-upgrade.timer" }) |unit| {
        const out = try c.run(&.{ "systemctl", "is-enabled", unit });
        if (!std.mem.eql(u8, std.mem.trimEnd(u8, out.stdout, "\n"), "masked"))
            try r.add(.fail, id, "{s} is not masked (UP-01)", .{unit});
    }
    // Present, not read: the binary is larger than a file the context reads whole.
    _ = c.root.statFile(c.io, "usr/sbin/zethro-update", .{}) catch |err| switch (err) {
        error.FileNotFound => try r.add(.fail, id, "zethro-update is missing (UP-01)", .{}),
        else => return err,
    };
    if (r.count(.fail) == before) try r.add(.ok, id, "zethro-update the only updater", .{});
}

pub fn listeners(c: *step.Ctx, r: *Report) !void {
    const out = try c.must(&.{ "ss", "-H", "-tuln" });
    var lines = std.mem.splitScalar(u8, out.stdout, '\n');
    while (lines.next()) |line| {
        var f = std.mem.tokenizeAny(u8, line, " \t");
        const netid = f.next() orelse continue;
        for (0..3) |_| _ = f.next();
        const local = f.next() orelse continue;
        const colon = std.mem.lastIndexOfScalar(u8, local, ':') orelse continue;
        const host, const port = .{ local[0..colon], local[colon + 1 ..] };
        if (std.mem.startsWith(u8, host, "127.") or std.mem.eql(u8, host, "[::1]")) continue;
        const tcp = std.mem.eql(u8, netid, "tcp");
        if (tcp and std.mem.eql(u8, port, "22")) {
            try r.add(.ok, "R-SEC-05", "listener {s} (SSH)", .{local});
        } else if (!tcp and (std.mem.eql(u8, port, "68") or std.mem.eql(u8, port, "546"))) {
            try r.add(.ok, "R-SEC-05", "client socket {s} (DHCP)", .{local});
        } else try r.add(.fail, "R-SEC-05", "unexpected listener {s} ({s})", .{ local, netid });
    }
}

const testing = std.testing;
const fake = @import("../../setup/fake.zig");

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

const ruleset = "table inet zethro {\n\tchain input {\n\t}\n}\n";

test "firewall: loaded equals the file, no ufw or firewalld; a difference fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try step.install(&t.ctx, sec_step.nftables);
    try step.install(&t.ctx, sec_step.unit_dropin);
    try t.fake.answer("nft -s list ruleset", ruleset);
    try t.fake.answer("unshare --net /usr/sbin/zethro-doctor --list-managed-ruleset", ruleset);
    try t.fake.refuse("dpkg-query", "no packages found");
    var r = report(t);
    try firewall(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try t.fake.answer("nft -s list ruleset", "table ip filter {\n}\n" ++ ruleset);
    var f = report(t);
    try firewall(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
    try t.fake.answer("nft -s list ruleset", ruleset);
    try t.fake.answer("dpkg-query -W -f=${db:Status-Status} ufw", "installed");
    var u = report(t);
    try firewall(&t.ctx, &u);
    try testing.expectEqual(@as(usize, 1), u.count(.fail));
    try t.fake.refuse("dpkg-query", "no packages found");
    try t.ctx.root.deleteFile(t.ctx.io, sec_step.unit_dropin.path);
    var d = report(t);
    try firewall(&t.ctx, &d);
    try testing.expectEqual(@as(usize, 1), d.count(.fail));
}

/// A system whose only updater is zethro-update (07 sec. 3, UP-01).
fn oneUpdater(t: *fake.Root) !void {
    try step.install(&t.ctx, sec_step.needrestart);
    try t.write("usr/sbin/zethro-update", "x");
    try t.fake.refuse("dpkg-query", "no packages found");
    try t.fake.answer("systemctl is-enabled ", "masked\n");
}

test "updates: zethro-update the only updater; unattended-upgrades or a timer fails (UP-01)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try oneUpdater(t);
    var r = report(t);
    try updates(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqual(@as(usize, 1), r.count(.ok));
    try t.fake.answer("dpkg-query -W -f=${db:Status-Status} unattended-upgrades", "installed");
    var u = report(t);
    try updates(&t.ctx, &u);
    try testing.expect(u.has(.fail, "unattended-upgrades is installed (UP-01)"));
    try t.fake.refuse("dpkg-query", "no packages found");
    try t.fake.answer("systemctl is-enabled apt-daily-upgrade.timer", "enabled\n");
    var f = report(t);
    try updates(&t.ctx, &f);
    try testing.expect(f.has(.fail, "apt-daily-upgrade.timer is not masked (UP-01)"));
    try t.fake.answer("systemctl is-enabled apt-daily-upgrade.timer", "masked\n");
    try t.ctx.root.deleteFile(t.ctx.io, "usr/sbin/zethro-update");
    var g = report(t);
    try updates(&t.ctx, &g);
    try testing.expect(g.has(.fail, "zethro-update is missing (UP-01)"));
}

const ss_ok =
    \\udp   UNCONN 0      0            127.0.0.54:53        0.0.0.0:*
    \\udp   UNCONN 0      0         127.0.0.53%lo:53        0.0.0.0:*
    \\udp   UNCONN 0      0      10.0.2.15%enp0s3:68        0.0.0.0:*
    \\udp   UNCONN 0      0      [fe80::5054:ff:fe12:3456]%enp0s3:546 [::]:*
    \\tcp   LISTEN 0      128             0.0.0.0:22        0.0.0.0:*
    \\tcp   LISTEN 0      4096      127.0.0.53%lo:53        0.0.0.0:*
    \\tcp   LISTEN 0      128                [::]:22           [::]:*
    \\tcp   LISTEN 0      4096              [::1]:631          [::]:*
    \\
;

test "listeners: SSH, loopback and DHCP clients pass; anything else on a real address fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("ss -H -tuln", ss_ok);
    var r = report(t);
    try listeners(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    const bad = ss_ok ++ "tcp   LISTEN 0      64              0.0.0.0:111       0.0.0.0:*\n" ++
        "udp   UNCONN 0      0               0.0.0.0:5355      0.0.0.0:*\n";
    try t.fake.answer("ss -H -tuln", bad);
    var f = report(t);
    try listeners(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 2), f.count(.fail));
    const named = f.lines.items[f.lines.items.len - 2].text;
    try testing.expect(std.mem.indexOf(u8, named, "0.0.0.0:111") != null);
}
