// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Doctor checks of the network (06-network, 09-testing sec. 5): R-NET-01 the netplan file
//! and its renderer; R-NET-02 each tool of 06 sec. 4 by name; R-NET-03 `netplan generate`
//! (NP-03); with R-NET-01 and R-NET-03, each static address of the netplan file read back
//! from the file and from its interface (NP-03, D06.2); R-NET-04 sshd's effective
//! configuration (`sshd -T`, SS-01 to SS-05), or SSH off under the strict profile of
//! R-SEC-10; R-NET-05 timesyncd and resolved running, the stub link, the resolver drop-in;
//! with R-NET-01, a migrated Wi-Fi interface (NP-06), its SSID and passphrase never shown.

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;
const net_step = @import("../../setup/steps/network.zig");
const options = @import("options.zig");

/// The commands of 06-network sec. 4 and R-NET-02, with `bridge` and `ssh-keygen`.
pub const tools = [_][]const u8{
    "ifconfig", "route",     "netstat",    "arp",    "ip",      "ss",         "bridge",
    "ping",     "tracepath", "traceroute", "mtr",    "dig",     "nslookup",   "host",
    "tcpdump",  "nmap",      "nc",         "iperf3", "ethtool", "whois",      "curl",
    "wget",     "rsync",     "ssh",        "scp",    "sftp",    "ssh-keygen",
};

pub fn netplan(c: *step.Ctx, r: *Report) !void {
    const id = "R-NET-01";
    const text = try c.read(net_step.netplan_path) orelse
        return r.add(.fail, id, "/etc/netplan/zethro.yaml missing", .{});
    const st = try c.root.statFile(c.io, net_step.netplan_path, .{});
    if (st.permissions.toMode() & 0o777 != 0o600)
        try r.add(.fail, id, "/etc/netplan/zethro.yaml is not mode 0600", .{});
    const renderer = switch (c.edition) {
        .server => "  renderer: networkd\n",
        .desktop => "  renderer: NetworkManager\n",
    };
    if (std.mem.indexOf(u8, text, renderer) == null)
        return r.add(.fail, id, "renderer of the {t} edition missing", .{c.edition});
    try r.add(.ok, id, "netplan renders to {s}", .{std.mem.trim(u8, renderer[12..], "\n")});
    for (try staticAddresses(c.arena, text)) |a| try r.add(.ok, id, "static {s} on {s}", .{
        a.address,
        a.name,
    });
}

/// R-NET-01: the netplan file, then the Wi-Fi interfaces of NP-06.
pub fn netplanFiles(c: *step.Ctx, r: *Report) !void {
    try netplan(c, r);
    try wifi(c, r);
}

/// NP-06: no `wpa-` line left in the interfaces file; the Wi-Fi file mode 0600 and each of
/// its interfaces named. Its SSID and passphrase are never read into a line.
pub fn wifi(c: *step.Ctx, r: *Report) !void {
    const id = "R-NET-01";
    if (try c.read(net_step.interfaces_path)) |text| if (std.mem.indexOf(u8, text, "wpa-") != null)
        try r.add(.fail, id, "a Wi-Fi stanza is left in /etc/network/interfaces (NP-06)", .{});
    const text = try c.read(net_step.wifi_path) orelse return;
    const st = try c.root.statFile(c.io, net_step.wifi_path, .{});
    if (st.permissions.toMode() & 0o777 != 0o600)
        try r.add(.fail, id, "/etc/netplan/zethro-wifi.yaml is not mode 0600", .{});
    var in_wifis = false;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const indent = line.len - std.mem.trimStart(u8, line, " ").len;
        if (indent <= 2 and line.len > indent) {
            in_wifis = std.mem.eql(u8, line, "  wifis:");
        } else if (in_wifis and indent == 4 and std.mem.endsWith(u8, line, ":")) {
            try r.add(.ok, id, "Wi-Fi {s} by netplan", .{line[4 .. line.len - 1]});
        }
    }
}

/// One address the netplan file sets on an interface.
pub const Address = struct { name: []const u8, address: []const u8 };

/// The `addresses` of each entry of the netplan file as `interfaces_write.zig` writes them:
/// the entry's name at four spaces, its list at six; a name server's list, deeper, is not one.
pub fn staticAddresses(arena: std.mem.Allocator, text: []const u8) ![]const Address {
    var out: std.ArrayList(Address) = .empty;
    var entry: ?[]const u8 = null;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const body = std.mem.trimStart(u8, line, " ");
        const indent = line.len - body.len;
        if (indent == 4 and std.mem.endsWith(u8, body, ":")) entry = body[0 .. body.len - 1];
        const key = "addresses: [";
        if (indent != 6 or !std.mem.startsWith(u8, body, key) or entry == null) continue;
        const list = std.mem.trimEnd(u8, body[key.len..], "]");
        var items = std.mem.splitSequence(u8, list, ", ");
        while (items.next()) |a| try out.append(arena, .{ .name = entry.?, .address = a });
    }
    return out.items;
}

pub fn commands(c: *step.Ctx, r: *Report) !void {
    var missing: usize = 0;
    for (tools) |name| {
        if (try onPath(c, name)) continue;
        missing += 1;
        try r.add(.fail, "R-NET-02", "{s} missing", .{name});
    }
    if (missing == 0) try r.add(.ok, "R-NET-02", "all {d} network commands present", .{tools.len});
}

/// True when `name` is a file in one of the system's command directories.
fn onPath(c: *step.Ctx, name: []const u8) !bool {
    for ([_][]const u8{ "usr/bin", "usr/sbin", "bin", "sbin" }) |dir| {
        const p = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ dir, name });
        if (c.root.statFile(c.io, p, .{})) |_| return true else |err| switch (err) {
            error.FileNotFound, error.NotDir => {},
            else => return err,
        }
    }
    return false;
}

/// R-NET-03: netplan generate, then each static address on its interface (NP-03).
pub fn generate(c: *step.Ctx, r: *Report) !void {
    try netplanGenerate(c, r);
    const text = try c.read(net_step.netplan_path) orelse return;
    for (try staticAddresses(c.arena, text)) |a| {
        const out = try c.run(&.{ "ip", "-o", "address", "show", "dev", a.name });
        const want = try std.fmt.allocPrint(c.arena, " {s} ", .{a.address});
        if (out.ok and std.mem.indexOf(u8, out.stdout, want) != null) {
            try r.add(.ok, "R-NET-03", "{s} in use on {s}", .{ a.address, a.name });
        } else try r.add(.fail, "R-NET-03", "{s} not on {s}", .{ a.address, a.name });
    }
}

fn netplanGenerate(c: *step.Ctx, r: *Report) !void {
    const out = try c.run(&.{ "netplan", "generate" });
    if (out.ok) return r.add(.ok, "R-NET-03", "netplan generate accepts the configuration", .{});
    const first = std.mem.sliceTo(out.stderr, '\n');
    try r.add(.fail, "R-NET-03", "netplan generate refuses: {s}", .{first});
}

pub fn sshd(c: *step.Ctx, r: *Report) !void {
    const id = "R-NET-04";
    const before = r.count(.fail);
    const out = try c.run(&.{ "sshd", "-T" });
    if (!out.ok) return r.add(.fail, id, "sshd -T fails", .{});
    const t = out.stdout;
    if (!std.mem.eql(u8, value(t, "permitrootlogin") orelse "", "no"))
        try r.add(.fail, id, "root login is not off", .{});
    if (!std.mem.eql(u8, value(t, "passwordauthentication") orelse "", "no"))
        try r.add(.warn, id, "password login on until an administrator has a key (SS-02)", .{});
    if (!std.mem.startsWith(u8, value(t, "kexalgorithms") orelse "", "sntrup761x25519-sha512,"))
        try r.add(.fail, id, "post-quantum key exchange is not first (SS-03)", .{});
    var ciphers = std.mem.splitScalar(u8, value(t, "ciphers") orelse "", ',');
    while (ciphers.next()) |cipher| if (!allowedCipher(cipher))
        try r.add(.fail, id, "cipher {s} outside SS-03", .{cipher});
    var lines = std.mem.splitScalar(u8, t, '\n');
    while (lines.next()) |line| if (std.mem.startsWith(u8, line, "hostkey ") and
        std.mem.indexOf(u8, line, "rsa") != null)
        try r.add(.fail, id, "RSA host key in use (SS-03)", .{});
    if (r.count(.fail) == before) try r.add(.ok, id, "sshd: keys, no root, modern algorithms", .{});
}

/// R-NET-04: sshd's configuration, then on the server its fail2ban jail; under the strict
/// profile one line, SSH off.
pub fn ssh(c: *step.Ctx, r: *Report) !void {
    if (try options.strict(c)) return r.add(.ok, "R-NET-04", options.ssh_off, .{});
    try sshd(c, r);
    try jail(c, r);
}

/// 07-security HD-13: the server's sshd jail, as fail2ban reports it running.
pub fn jail(c: *step.Ctx, r: *Report) !void {
    if (c.edition != .server) return;
    const id = "R-NET-04";
    const want = [_][2][]const u8{
        .{ "maxretry", "5" }, .{ "findtime", "600" }, .{ "bantime", "3600" },
    };
    for (want) |w| {
        const out = try c.run(&.{ "fail2ban-client", "get", "sshd", w[0] });
        const have = std.mem.trimEnd(u8, out.stdout, "\n");
        if (!out.ok or !std.mem.eql(u8, have, w[1]))
            return r.add(.fail, id, "fail2ban sshd jail: {s} is not {s} (SS-06)", .{ w[0], w[1] });
    }
    try r.add(.ok, id, "fail2ban sshd jail: maxretry 5, findtime 600, bantime 3600", .{});
}

/// The value of `key` in the output of `sshd -T`, one `key value` per line.
fn value(text: []const u8, key: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (line.len > key.len and std.mem.startsWith(u8, line, key) and line[key.len] == ' ')
            return line[key.len + 1 ..];
    }
    return null;
}

fn allowedCipher(c: []const u8) bool {
    for ([_][]const u8{
        "chacha20-poly1305@openssh.com", "aes256-gcm@openssh.com", "aes128-gcm@openssh.com",
    }) |a| if (std.mem.eql(u8, a, c)) return true;
    return false;
}

pub fn resolver(c: *step.Ctx, r: *Report) !void {
    const id = "R-NET-05";
    for ([_][]const u8{ "systemd-timesyncd.service", "systemd-resolved.service" }) |unit| {
        const out = try c.run(&.{ "systemctl", "is-active", unit });
        if (std.mem.eql(u8, std.mem.trimEnd(u8, out.stdout, "\n"), "active")) {
            try r.add(.ok, id, "{s} running", .{unit});
        } else try r.add(.fail, id, "{s} not running", .{unit});
    }
    var buf: [256]u8 = undefined;
    const n = c.root.readLink(c.io, net_step.stub_link, &buf) catch |err| switch (err) {
        error.FileNotFound, error.NotLink => 0,
        else => return err,
    };
    if (!std.mem.eql(u8, buf[0..n], net_step.stub_target))
        try r.add(.fail, id, "/etc/resolv.conf is not the stub link", .{});
    if (!try step.current(c, net_step.resolved))
        try r.add(.fail, id, "resolver drop-in differs from 06 sec. 3", .{});
}

const testing = std.testing;
const fake = @import("../../setup/fake.zig");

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
    try step.install(&t.ctx, try net_step.netplan(&t.ctx, .{}));
    var r = report(t);
    try netplan(&t.ctx, &r);
    try generate(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try t.fake.refuse("netplan generate", "zethro.yaml:3:1: Error");
    var f = report(t);
    try generate(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
}

const static_file = "auto enp0s2\niface enp0s2 inet static\n address 10.0.2.20/24\n" ++
    " gateway 10.0.2.2\n dns-nameservers 10.0.2.3\n";

test "netplan and generate read a static address back (06 NP-03, 09-testing MX-08)" {
    var t = try fake.Root.init();
    defer t.deinit();
    const parsed = try @import("../../setup/interfaces.zig").parse(t.ctx.arena, static_file);
    try step.install(&t.ctx, try net_step.netplan(&t.ctx, parsed.migrated));
    var r = report(t);
    try netplan(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqualStrings("static 10.0.2.20/24 on enp0s2", r.lines.items[1].text);
    // The name server's list is not an address of the interface.
    try testing.expectEqual(@as(usize, 2), r.lines.items.len);
    const ip = "ip -o address show dev enp0s2";
    try t.fake.answer(ip, "2: enp0s2    inet 10.0.2.20/24 brd 10.0.2.255 scope global enp0s2\n");
    var g = report(t);
    try generate(&t.ctx, &g);
    try testing.expectEqual(@as(usize, 0), g.count(.fail));
    try testing.expectEqualStrings("10.0.2.20/24 in use on enp0s2", g.lines.items[1].text);
    // DHCP's address on the interface instead of the static one fails.
    try t.fake.answer(ip, "2: enp0s2    inet 10.0.2.15/24 brd 10.0.2.255 scope global enp0s2\n");
    var f = report(t);
    try generate(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
    try testing.expectEqualStrings("10.0.2.20/24 not on enp0s2", f.lines.items[1].text);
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

test "jail: the server's sshd jail as 07 HD-13 sets it; the desktop has none" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("fail2ban-client get sshd maxretry", "5\n");
    try t.fake.answer("fail2ban-client get sshd findtime", "600\n");
    try t.fake.answer("fail2ban-client get sshd bantime", "3600\n");
    var r = report(t);
    try jail(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    const want = "fail2ban sshd jail: maxretry 5, findtime 600, bantime 3600";
    try testing.expectEqualStrings(want, r.lines.items[0].text);
    try t.fake.answer("fail2ban-client get sshd maxretry", "3\n");
    var f = report(t);
    try jail(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
    t.ctx.edition = .desktop;
    var d = report(t);
    try jail(&t.ctx, &d);
    try testing.expectEqual(@as(usize, 0), d.lines.items.len);
}

test {
    _ = @import("network_wifi_test.zig");
}
