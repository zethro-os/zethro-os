// SPDX-License-Identifier: BSD-2-Clause
//! The migration of 06-network NP-01: reads Debian's `/etc/network/interfaces` and gives
//! the netplan entries for what it configured, so the netplan file takes over. Covered:
//! `inet dhcp`, `inet6 dhcp` and `inet6 auto` (the default of the netplan file already
//! covers them) and `inet static` with `address`, `netmask`, `gateway` and
//! `dns-nameservers`. Anything else (bonds, bridges, VLANs, hooks, `source` lines) is
//! refused, so the step stops and the file stays as it is.
//!
//! Invariants: an interface name passes the allow-list of the kernel's names (SC-02);
//! addresses are written only after `std.net` parsed them.

const std = @import("std");
const Io = std.Io;

pub const max_ifaces = 32;

pub const Static = struct {
    name: []const u8,
    /// Address with its prefix length, e.g. `192.0.2.10/24`.
    address: []const u8,
    gateway: ?[]const u8,
    dns: []const []const u8,
};

pub const Config = struct {
    /// Interfaces other than `lo` that the file configured.
    names: []const []const u8,
    statics: []const Static,

    /// True when the file configures nothing but `lo`.
    pub fn empty(c: Config) bool {
        return c.names.len == 0;
    }
};

pub const Error = error{ OutOfMemory, Unmigratable, BadName, BadAddress };

/// Parses the file. Slices borrow from `text`, except the addresses built in `arena`.
pub fn parse(arena: std.mem.Allocator, text: []const u8) Error!Config {
    _ = arena;
    _ = text;
    return error.Unmigratable;
}

/// The netplan `ethernets` entries of the static interfaces, indented for the file.
pub fn writeStatics(w: *Io.Writer, statics: []const Static) Io.Writer.Error!void {
    _ = w;
    _ = statics;
}

/// The file NP-01 leaves: loopback only.
pub const loopback =
    \\# Managed by zethro-setup; rule NP-01; the network is configured in /etc/netplan/zethro.yaml
    \\auto lo
    \\iface lo inet loopback
    \\
;

const testing = std.testing;

test "the installer's DHCP file migrates to the default" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const c = try parse(a.allocator(),
        \\# This file describes the network interfaces available on your system
        \\source /etc/network/interfaces.d/*
        \\
        \\# The loopback network interface
        \\auto lo
        \\iface lo inet loopback
        \\
        \\# The primary network interface
        \\allow-hotplug enp0s2
        \\iface enp0s2 inet dhcp
        \\iface enp0s2 inet6 auto
        \\
    );
    try testing.expect(!c.empty());
    try testing.expectEqualStrings("enp0s2", c.names[0]);
    try testing.expectEqual(@as(usize, 0), c.statics.len);
}

test "loopback only is empty" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    try testing.expect((try parse(a.allocator(), loopback)).empty());
}

test "a static address with netmask, gateway and DNS becomes a netplan entry" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const c = try parse(a.allocator(),
        \\auto eth0
        \\iface eth0 inet static
        \\    address 192.0.2.10
        \\    netmask 255.255.255.0
        \\    gateway 192.0.2.1
        \\    dns-nameservers 192.0.2.53 192.0.2.54
        \\
    );
    try testing.expectEqual(@as(usize, 1), c.statics.len);
    try testing.expectEqualStrings("192.0.2.10/24", c.statics[0].address);
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try writeStatics(&out.writer, c.statics);
    try testing.expectEqualStrings(
        \\    eth0:
        \\      dhcp4: false
        \\      addresses: [192.0.2.10/24]
        \\      routes:
        \\        - to: default
        \\          via: 192.0.2.1
        \\      nameservers:
        \\        addresses: [192.0.2.53, 192.0.2.54]
        \\
    , out.written());
}

test "address with a prefix length, no gateway" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const c = try parse(a.allocator(), "iface ens3 inet static\n address 10.0.0.2/8\n");
    try testing.expectEqualStrings("10.0.0.2/8", c.statics[0].address);
    try testing.expect(c.statics[0].gateway == null);
}

test "what is not covered is refused" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const arena = a.allocator();
    const unmigratable = [_][]const u8{
        "iface br0 inet dhcp\n bridge_ports eth0\n",
        "iface eth0 inet manual\n",
        "iface eth0 inet6 static\n address ::1\n",
        "iface eth0 inet static\n up ip link\n",
        "source-directory /etc/x\n",
    };
    for (unmigratable) |text| try testing.expectError(error.Unmigratable, parse(arena, text));
    try testing.expectError(error.BadName, parse(arena, "iface e;th0 inet dhcp\n"));
    const bad = [_][]const u8{
        "iface eth0 inet static\n address 999.1.1.1/24\n",
        "iface eth0 inet static\n address 10.0.0.1\n netmask 255.0.255.0\n",
    };
    for (bad) |text| try testing.expectError(error.BadAddress, parse(arena, text));
}
