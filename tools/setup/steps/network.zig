// SPDX-License-Identifier: BSD-2-Clause
//! Step 5 `network` of 03-installer sec. 3, network part (06-network sec. 1 to 3, R-NET-01,
//! R-NET-03, R-NET-05): the netplan file with the edition's renderer, Debian's interfaces
//! file migrated into it (NP-01), systemd-resolved with its drop-in and the stub link, and
//! systemd-timesyncd. The netplan file is checked by `netplan generate` on a copy of the
//! tree before it takes effect, so a wrong file leaves the running one (NP-03, ST-02).
//!
//! Invariants: the interfaces file is replaced only after the netplan file that takes its
//! place is in place, and its original is kept as `interfaces.zethro-backup` (NP-01).

const std = @import("std");
const step = @import("../step.zig");
const interfaces = @import("../interfaces.zig");

pub const netplan_path = "etc/netplan/zethro.yaml";
pub const resolved_path = "etc/systemd/resolved.conf.d/50-zethro-dns.conf";
pub const interfaces_path = "etc/network/interfaces";
pub const backup_path = "etc/network/interfaces.zethro-backup";
pub const stub_link = "etc/resolv.conf";
pub const stub_target = "../run/systemd/resolve/stub-resolv.conf";

const netplan_body = step.body(@embedFile("conf_netplan"));
const resolved_body = step.body(@embedFile("conf_resolved"));

pub const step_def: step.Step = .{ .name = "network", .check = check, .apply = apply };

/// The netplan file of the edition (06 sec. 2): the repository's file with the renderer of
/// 06 sec. 1, then the static interfaces NP-01 migrated.
pub fn netplan(c: *step.Ctx, statics: []const interfaces.Static) !step.Managed {
    _ = c;
    _ = statics;
    return error.NotImplemented;
}

pub const resolved: step.Managed = .{
    .path = resolved_path,
    .rule = "R-NET-05",
    .body = resolved_body,
};

/// The units of 06 sec. 1 and 3 for the edition.
pub fn units(edition: step.Edition) []const []const u8 {
    _ = edition;
    return &.{};
}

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

const installer_file =
    \\source /etc/network/interfaces.d/*
    \\auto lo
    \\iface lo inet loopback
    \\allow-hotplug enp0s2
    \\iface enp0s2 inet dhcp
    \\
;

fn enabled(t: *fake.Root) !void {
    try t.fake.on("systemctl is-enabled", .{ .ok = true, .stdout = "enabled\n", .stderr = "" });
}

test "netplan: renderer by edition, every Ethernet interface by DHCP, mode 0600" {
    var t = try fake.Root.init();
    defer t.deinit();
    const s = try netplan(&t.ctx, &.{});
    try testing.expectEqual(@as(std.posix.mode_t, 0o600), s.mode);
    try testing.expect(std.mem.indexOf(u8, s.body, "  renderer: networkd\n") != null);
    try testing.expect(std.mem.indexOf(u8, s.body, "dhcp4: true") != null);
    try testing.expect(std.mem.indexOf(u8, s.body, "dhcp6: true") != null);
    t.ctx.edition = .desktop;
    const d = try netplan(&t.ctx, &.{});
    try testing.expect(std.mem.indexOf(u8, d.body, "  renderer: NetworkManager\n") != null);
    try testing.expect(std.mem.indexOf(u8, d.body, "networkd") == null);
}

test "resolved drop-in parses: [Resolve] with DNS over TLS and DNSSEC (CF-02)" {
    var section: []const u8 = "";
    var dot = false;
    var dnssec = false;
    var it = std.mem.splitScalar(u8, resolved_body, '\n');
    while (it.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        if (line[0] == '[') {
            section = line;
            continue;
        }
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse return error.NotKeyValue;
        try testing.expectEqualStrings("[Resolve]", section);
        const key = line[0..eq];
        const value = line[eq + 1 ..];
        if (std.mem.eql(u8, key, "DNSOverTLS")) dot = std.mem.eql(u8, value, "opportunistic");
        if (std.mem.eql(u8, key, "DNSSEC")) dnssec = std.mem.eql(u8, value, "allow-downgrade");
    }
    try testing.expect(dot and dnssec);
}

test "apply on a stage-1 system: netplan in place, interfaces migrated, units on" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(interfaces_path, installer_file);
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(t.fake.called("netplan generate --root-dir "));
    try testing.expect(t.fake.called("ifdown --force enp0s2"));
    try testing.expect(t.fake.called("systemctl enable --now systemd-networkd.service"));
    try testing.expect(t.fake.called("systemctl enable --now systemd-resolved.service"));
    try testing.expect(t.fake.called("systemctl enable --now systemd-timesyncd.service"));
    try testing.expect(t.fake.called("netplan apply"));
    try testing.expectEqualStrings(installer_file, (try t.ctx.read(backup_path)).?);
    try testing.expectEqualStrings(interfaces.loopback, (try t.ctx.read(interfaces_path)).?);
    var buf: [256]u8 = undefined;
    const n = try t.ctx.root.readLink(t.ctx.io, stub_link, &buf);
    try testing.expectEqualStrings(stub_target, buf[0..n]);
    try enabled(t);
    try testing.expect(try check(&t.ctx));
}

test "a static interface is carried into the netplan file" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(interfaces_path, "auto eth0\niface eth0 inet static\n address 192.0.2.10/24\n");
    try apply(&t.ctx);
    const got = (try t.ctx.read(netplan_path)).?;
    try testing.expect(std.mem.indexOf(u8, got, "addresses: [192.0.2.10/24]") != null);
}

test "a netplan file netplan rejects leaves the old one and the interfaces file" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(interfaces_path, installer_file);
    try t.write(netplan_path, "old\n");
    const err = "zethro.yaml:4:3: Error";
    try t.fake.on("netplan generate", .{ .ok = false, .stdout = "", .stderr = err });
    try testing.expectError(error.Invalid, apply(&t.ctx));
    try testing.expectEqualStrings("old\n", (try t.ctx.read(netplan_path)).?);
    try testing.expectEqualStrings(installer_file, (try t.ctx.read(interfaces_path)).?);
    try testing.expect(!t.fake.called("netplan apply"));
}

test "an interfaces file the migration does not cover stops the step untouched" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(interfaces_path, "iface br0 inet dhcp\n bridge_ports eth0\n");
    try testing.expectError(error.Unmigratable, apply(&t.ctx));
    try testing.expect(try t.ctx.read(netplan_path) == null);
}
