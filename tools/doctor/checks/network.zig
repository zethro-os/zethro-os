// SPDX-License-Identifier: BSD-2-Clause
//! Doctor checks of the network (06-network, 09-testing sec. 5): R-NET-01 the netplan file
//! and its renderer; R-NET-02 each tool of 06 sec. 4 by name; R-NET-03 `netplan generate`
//! (NP-03); R-NET-04 sshd's effective configuration (`sshd -T`, SS-01 to SS-05); R-NET-05
//! timesyncd and resolved running, the stub link, the resolver drop-in.

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;

/// The commands of 06-network sec. 4 and R-NET-02, with `bridge` and `ssh-keygen`.
pub const tools = [_][]const u8{
    "ifconfig", "route",     "netstat",    "arp",    "ip",      "ss",         "bridge",
    "ping",     "tracepath", "traceroute", "mtr",    "dig",     "nslookup",   "host",
    "tcpdump",  "nmap",      "nc",         "iperf3", "ethtool", "whois",      "curl",
    "wget",     "rsync",     "ssh",        "scp",    "sftp",    "ssh-keygen",
};

pub fn netplan(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

pub fn commands(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

pub fn generate(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

pub fn sshd(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

pub fn resolver(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

const testing = std.testing;
const fake = @import("../../setup/fake.zig");
const net_step = @import("../../setup/steps/network.zig");

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

test "commands: each tool found in a system directory; a missing one is named" {
    var t = try fake.Root.init();
    defer t.deinit();
    for (tools) |name| try t.write(try std.fmt.allocPrint(t.ctx.arena, "usr/bin/{s}", .{name}), "");
    var r = report(t);
    try commands(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try t.ctx.root.deleteFile(t.ctx.io, "usr/bin/nmap");
    var f = report(t);
    try commands(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
    var named = false;
    for (f.lines.items) |l| named = named or std.mem.indexOf(u8, l.text, "nmap") != null;
    try testing.expect(named);
}

const sshd_t =
    \\port 22
    \\permitrootlogin no
    \\passwordauthentication no
    \\kexalgorithms sntrup761x25519-sha512,sntrup761x25519-sha512@openssh.com,curve25519-sha256
    \\ciphers chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes128-gcm@openssh.com
    \\hostkey /etc/ssh/ssh_host_ed25519_key
    \\hostkey /etc/ssh/ssh_host_ecdsa_key
    \\maxauthtries 3
    \\x11forwarding no
    \\allowagentforwarding no
    \\loglevel VERBOSE
    \\
;

test "sshd: the settings of SS-01 to SS-05; root login fails, passwords warn" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("sshd -T", sshd_t);
    var r = report(t);
    try sshd(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail) + r.count(.warn));
    const a = t.ctx.arena;
    const root_on = "permitrootlogin yes";
    const bad = try std.mem.replaceOwned(u8, a, sshd_t, "permitrootlogin no", root_on);
    try t.fake.answer("sshd -T", bad);
    var f = report(t);
    try sshd(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
    const pw_on = "passwordauthentication yes";
    const pw = try std.mem.replaceOwned(u8, a, sshd_t, "passwordauthentication no", pw_on);
    try t.fake.answer("sshd -T", pw);
    var w = report(t);
    try sshd(&t.ctx, &w);
    try testing.expectEqual(@as(usize, 1), w.count(.warn));
    const rsa = try std.mem.concat(a, u8, &.{ sshd_t, "hostkey /etc/ssh/ssh_host_rsa_key\n" });
    try t.fake.answer("sshd -T", rsa);
    var k = report(t);
    try sshd(&t.ctx, &k);
    try testing.expectEqual(@as(usize, 1), k.count(.fail));
}

test "netplan and generate: the managed file with its mode; generate must pass" {
    var t = try fake.Root.init();
    defer t.deinit();
    try step.install(&t.ctx, try net_step.netplan(&t.ctx, &.{}));
    var r = report(t);
    try netplan(&t.ctx, &r);
    try generate(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try t.fake.refuse("netplan generate", "zethro.yaml:3:1: Error");
    var f = report(t);
    try generate(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
}

test "resolver: services active, stub link, drop-in; an inactive timesyncd fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try step.install(&t.ctx, net_step.resolved);
    try t.ctx.root.createDirPath(t.ctx.io, "etc");
    try t.ctx.root.symLink(t.ctx.io, net_step.stub_target, net_step.stub_link, .{});
    try t.fake.answer("systemctl is-active", "active\n");
    var r = report(t);
    try resolver(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    const inactive: step.Output = .{ .ok = false, .stdout = "inactive\n", .stderr = "" };
    try t.fake.on("systemctl is-active systemd-timesyncd.service", inactive);
    var f = report(t);
    try resolver(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
}
