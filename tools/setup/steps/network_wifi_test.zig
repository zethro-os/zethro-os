// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of the Wi-Fi part of the step `network` (06-network NP-06): machine H1's
//! stanza migrated into `/etc/netplan/zethro-wifi.yaml`, mode 0600, the passphrase in no
//! log; refused without `wpa_supplicant`.

const std = @import("std");
const step = @import("../step.zig");
const fake = @import("../fake.zig");
const interfaces = @import("../interfaces.zig");
const network = @import("network.zig");

const testing = std.testing;

const h1 =
    \\source /etc/network/interfaces.d/*
    \\auto lo
    \\iface lo inet loopback
    \\allow-hotplug wlo1
    \\iface wlo1 inet dhcp
    \\
++ "\twpa-ssid Home Net \"5G\"\n\twpa-psk  correct horse battery\n";

test "NP-06: H1's stanza becomes zethro-wifi.yaml, mode 0600; interfaces keeps lo" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(network.interfaces_path, h1);
    try t.write("usr/sbin/wpa_supplicant", "");
    try testing.expect(!try network.check(&t.ctx));
    try network.apply(&t.ctx);
    const wifi = (try t.ctx.read(network.wifi_path)).?;
    try testing.expect(std.mem.indexOf(u8, wifi, "  wifis:\n    wlo1:\n") != null);
    try testing.expect(std.mem.indexOf(u8, wifi, "password: \"correct horse battery\"") != null);
    const st = try t.ctx.root.statFile(t.ctx.io, network.wifi_path, .{});
    try testing.expectEqual(@as(std.posix.mode_t, 0o600), st.permissions.toMode() & 0o777);
    // The main netplan file carries nothing of the Wi-Fi interface.
    const main = (try t.ctx.read(network.netplan_path)).?;
    try testing.expect(std.mem.indexOf(u8, main, "wlo1") == null);
    try testing.expect(t.fake.called("ifdown --force wlo1"));
    try testing.expect(t.fake.called("netplan apply"));
    const left = (try t.ctx.read(network.interfaces_path)).?;
    try testing.expectEqualStrings(interfaces.loopback, left);
    try testing.expectEqualStrings(h1, (try t.ctx.read(network.backup_path)).?);
    // ST-06: the passphrase is in no log line.
    try testing.expect(std.mem.indexOf(u8, t.logged(), "correct horse") == null);
    try t.fake.on("systemctl is-enabled", .{ .ok = true, .stdout = "enabled\n", .stderr = "" });
    try testing.expect(try network.check(&t.ctx));
    // The backup holds the passphrase: root's alone, and one an earlier release left is
    // tightened.
    const mode = struct {
        fn of(r: *fake.Root) !std.posix.mode_t {
            const b = try r.ctx.root.statFile(r.ctx.io, network.backup_path, .{});
            return b.permissions.toMode() & 0o777;
        }
    }.of;
    try testing.expectEqual(@as(std.posix.mode_t, 0o600), try mode(t));
    try t.ctx.root.setFilePermissions(t.ctx.io, network.backup_path, .fromMode(0o644), .{});
    try testing.expect(!try network.check(&t.ctx));
    try network.apply(&t.ctx);
    try testing.expectEqual(@as(std.posix.mode_t, 0o600), try mode(t));
}

test "NP-06: without wpa_supplicant the stanza is refused and nothing changes" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(network.interfaces_path, h1);
    try testing.expectError(error.Unmigratable, network.apply(&t.ctx));
    try testing.expectEqualStrings(h1, (try t.ctx.read(network.interfaces_path)).?);
    try testing.expect(try t.ctx.read(network.wifi_path) == null);
    try testing.expect(!t.fake.called("ifdown"));
}

test "NP-06: no Wi-Fi interface, no Wi-Fi file" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(network.interfaces_path, "auto eth0\niface eth0 inet dhcp\n");
    try network.apply(&t.ctx);
    try testing.expect(try t.ctx.read(network.wifi_path) == null);
}
