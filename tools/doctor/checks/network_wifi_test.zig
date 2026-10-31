// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of the doctor's Wi-Fi check (06-network NP-06, 09-testing sec. 5): the
//! installer's stanza gone from the interfaces file, the netplan file's mode, the interface
//! named and its SSID and passphrase never.

const std = @import("std");
const fake = @import("../../setup/fake.zig");
const net_step = @import("../../setup/steps/network.zig");
const interfaces = @import("../../setup/interfaces.zig");
const Report = @import("../report.zig").Report;
const network = @import("network.zig");

const testing = std.testing;

const wifi_file =
    \\network:
    \\  version: 2
    \\  wifis:
    \\    wlo1:
    \\      dhcp4: true
    \\      access-points:
    \\        "Home Net":
    \\          password: "correct horse battery"
    \\
;

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

fn secretShown(r: Report) bool {
    for (r.lines.items) |l| if (std.mem.indexOf(u8, l.text, "Home Net") != null or
        std.mem.indexOf(u8, l.text, "correct horse") != null) return true;
    return false;
}

test "wifi: the interface named, the stanza gone, mode 0600" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(net_step.interfaces_path, interfaces.loopback);
    try t.write(net_step.wifi_path, wifi_file);
    try t.ctx.root.setFilePermissions(t.ctx.io, net_step.wifi_path, .fromMode(0o600), .{});
    var r = report(t);
    try network.wifi(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqualStrings("Wi-Fi wlo1 by netplan", r.lines.items[0].text);
    try testing.expect(!secretShown(r));
}

test "wifi: a stanza left in the interfaces file fails, its secrets unshown" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(net_step.interfaces_path, "iface wlo1 inet dhcp\n\twpa-ssid Home Net\n" ++
        "\twpa-psk  correct horse battery\n");
    var r = report(t);
    try network.wifi(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.fail));
    try testing.expect(!secretShown(r));
}

test "wifi: the Wi-Fi file readable by others fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(net_step.wifi_path, wifi_file);
    try t.ctx.root.setFilePermissions(t.ctx.io, net_step.wifi_path, .fromMode(0o644), .{});
    var r = report(t);
    try network.wifi(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.fail));
}

test "wifi: no Wi-Fi, no line" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(net_step.interfaces_path, interfaces.loopback);
    var r = report(t);
    try network.wifi(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.lines.items.len);
}
