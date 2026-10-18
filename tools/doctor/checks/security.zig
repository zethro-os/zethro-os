// SPDX-License-Identifier: BSD-2-Clause
//! Doctor checks of the security baseline so far (07-security, 09-testing sec. 5): R-SEC-01,
//! the loaded ruleset equals the managed file with its local files, loaded in an empty
//! network namespace and listed the same way, and no other firewall tool is installed
//! (FW-03); R-SEC-03, the updates configuration and its timer; R-SEC-05, every socket that
//! listens on a non-loopback address is SSH or a DHCP client of systemd-networkd.

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;

/// The doctor package's file that loads `/etc/nftables.conf` and lists the result.
pub const nft_list = "/usr/share/zethro/doctor/nft-list.conf";

pub fn firewall(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

pub fn updates(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

pub fn listeners(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

const testing = std.testing;
const fake = @import("../../setup/fake.zig");
const sec_step = @import("../../setup/steps/security.zig");

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

const ruleset = "table inet zethro {\n\tchain input {\n\t}\n}\n";

test "firewall: loaded equals the file, no ufw or firewalld; a difference fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try step.install(&t.ctx, sec_step.nftables);
    try t.fake.answer("nft -s list ruleset", ruleset);
    try t.fake.answer("unshare --net nft -s -f " ++ nft_list, ruleset);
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
}

test "updates: the managed files and the timer; a disabled timer fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try step.install(&t.ctx, sec_step.unattended);
    try step.install(&t.ctx, sec_step.needrestart);
    try t.fake.answer("systemctl is-enabled apt-daily-upgrade.timer", "enabled\n");
    var r = report(t);
    try updates(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    const disabled: step.Output = .{ .ok = false, .stdout = "disabled\n", .stderr = "" };
    try t.fake.on("systemctl is-enabled apt-daily-upgrade.timer", disabled);
    var f = report(t);
    try updates(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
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
