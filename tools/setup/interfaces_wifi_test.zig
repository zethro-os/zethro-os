// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of the Wi-Fi migration of `interfaces.zig` (06-network NP-06): the stanza as
//! the installer wrote it on machine H1 of the hardware checklist, and every refusal.

const std = @import("std");
const mod = @import("interfaces.zig");

const testing = std.testing;

/// `n` copies of `c`.
fn repeat(comptime c: u8, comptime n: usize) *const [n]u8 {
    const text = comptime blk: {
        const out: [n]u8 = @splat(c);
        break :blk out;
    };
    return &text;
}

/// netcfg 1.197's file for an install over Wi-Fi (V, the strings of its `netcfg` binary:
/// `\twpa-ssid %s`, `\twpa-psk  %s`); the SSID and passphrase hold spaces and a quote.
const h1 =
    \\# This file describes the network interfaces available on your system
    \\# and how to activate them. For more information, see interfaces(5).
    \\
    \\source /etc/network/interfaces.d/*
    \\
    \\# The loopback network interface
    \\auto lo
    \\iface lo inet loopback
    \\
    \\# The primary network interface
    \\allow-hotplug wlo1
    \\iface wlo1 inet dhcp
    \\
++ "\twpa-ssid Home Net \"5G\"\n\twpa-psk  correct horse battery\n";

test "NP-06: the installer's Wi-Fi stanza of machine H1 migrates" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const c = try mod.parse(a.allocator(), h1);
    try testing.expect(!c.empty());
    try testing.expectEqualStrings("wlo1", c.names[0]);
    try testing.expectEqual(@as(usize, 0), c.migrated.ethernets.len);
    try testing.expectEqual(@as(usize, 1), c.migrated.wifis.len);
    const w = c.migrated.wifis[0];
    try testing.expectEqualStrings("wlo1", w.iface.name);
    try testing.expect(w.iface.dhcp4);
    try testing.expectEqualStrings("Home Net \"5G\"", w.ssid);
    try testing.expectEqualStrings("correct horse battery", w.psk);
}

test "NP-06: the wifis section, SSID and PSK quoted and escaped" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const c = try mod.parse(a.allocator(), h1);
    var out: std.Io.Writer.Allocating = .init(a.allocator());
    try mod.writeWifis(&out.writer, c.migrated.wifis);
    try testing.expectEqualStrings(
        \\  wifis:
        \\    wlo1:
        \\      dhcp4: true
        \\      access-points:
        \\        "Home Net \"5G\"":
        \\          password: "correct horse battery"
        \\
    , out.written());
    // The main netplan file gets nothing of the Wi-Fi interface.
    var main: std.Io.Writer.Allocating = .init(a.allocator());
    try mod.write(&main.writer, c.migrated);
    try testing.expectEqualStrings("", main.written());
}

test "NP-06: a static Wi-Fi interface, a 64-digit hexadecimal PSK, a backslash" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const hex = "0123456789abcdef0123456789abcdef0123456789ABCDEF0123456789ABCDEF";
    const c = try mod.parse(a.allocator(), "auto wlp2s0\niface wlp2s0 inet static\n" ++
        " address 192.0.2.30/24\n gateway 192.0.2.1\n wpa-ssid lab\\net\n wpa-psk " ++
        hex ++ "\n");
    var out: std.Io.Writer.Allocating = .init(a.allocator());
    try mod.writeWifis(&out.writer, c.migrated.wifis);
    try testing.expectEqualStrings(
        \\  wifis:
        \\    wlp2s0:
        \\      dhcp4: false
        \\      addresses: [192.0.2.30/24]
        \\      routes:
        \\        - to: default
        \\          via: 192.0.2.1
        \\      access-points:
        \\        "lab\\net":
        \\          password: "
    ++ hex ++ "\"\n", out.written());
}

test "NP-06: what is refused" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const head = "iface wlo1 inet dhcp\n";
    const ok_psk = " wpa-psk  passphrase\n";
    const refused = [_][]const u8{
        head ++ " wpa-ssid net\n",
        head ++ ok_psk,
        head ++ " wpa-conf /etc/wpa_supplicant/wpa_supplicant.conf\n",
        head ++ " wpa-ssid net\n" ++ ok_psk ++ " wpa-key-mgmt WPA-PSK\n",
        head ++ " wireless-essid net\n",
        head ++ " wpa-ssid net\n wpa-psk  short\n",
        head ++ " wpa-ssid net\n wpa-psk  " ++ repeat('x', 64) ++ "\n",
        head ++ " wpa-ssid " ++ repeat('s', 33) ++ "\n" ++ ok_psk,
        head ++ " wpa-ssid net\x07\n" ++ ok_psk,
        head ++ " wpa-ssid net\n" ++ ok_psk ++ " wpa-ssid other\n",
        head ++ " wpa-ssid net\n" ++ ok_psk ++
            "iface br0 inet dhcp\n bridge_ports wlo1\n",
    };
    for (refused) |text| {
        const got = mod.parse(a.allocator(), text);
        if (got) |_| {
            std.debug.print("accepted: {s}\n", .{text});
            return error.TestUnexpectedResult;
        } else |_| {}
    }
}
