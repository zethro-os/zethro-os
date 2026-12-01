// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `interfaces.zig` (06-network NP-01, NP-05), kept
//! apart so each file stays within STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const mod = @import("interfaces.zig");
const Migrated = mod.Migrated;
const dotted = mod.dotted;
const loopback = mod.loopback;
const one = mod.one;
const parse = mod.parse;
const write = mod.write;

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
    try testing.expectEqual(@as(usize, 0), c.migrated.ethernets.len);
}

test "the installer's static file, as netcfg 1.197 writes it, migrates (09-testing MX-08)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    // V, the strings of /bin/netcfg 1.197: tab-indented options; no dns-* line without a
    // name server, no dns-search without a domain.
    const c = try parse(a.allocator(), "# This file describes the network interfaces" ++
        " available on your system\n# and how to activate them. For more information," ++
        " see interfaces(5).\n\nsource /etc/network/interfaces.d/*\n\n" ++
        "# The loopback network interface\nauto lo\niface lo inet loopback\n\n" ++
        "# The primary network interface\nallow-hotplug enp0s2\niface enp0s2 inet static\n" ++
        "\taddress 10.0.2.20/24\n\tgateway 10.0.2.2\n");
    const e = c.migrated.ethernets;
    try testing.expectEqual(@as(usize, 1), e.len);
    try testing.expectEqualStrings("enp0s2", e[0].name);
    try testing.expectEqualStrings("10.0.2.20/24", e[0].addresses[0]);
    try testing.expectEqualStrings("10.0.2.2", e[0].gateway4.?);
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
    try testing.expectEqual(@as(usize, 1), c.migrated.ethernets.len);
    try testing.expectEqualStrings("192.0.2.10/24", c.migrated.ethernets[0].addresses[0]);
    try expectWritten(c.migrated,
        \\    eth0:
        \\      dhcp4: false
        \\      addresses: [192.0.2.10/24]
        \\      routes:
        \\        - to: default
        \\          via: 192.0.2.1
        \\      nameservers:
        \\        addresses: [192.0.2.53, 192.0.2.54]
        \\
    );
}

fn expectWritten(m: Migrated, want: []const u8) !void {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try write(&out.writer, m);
    try testing.expectEqualStrings(want, out.written());
}

test "address with a prefix length, no gateway" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const c = try parse(a.allocator(), "iface ens3 inet static\n address 10.0.0.2/8\n");
    try testing.expectEqualStrings("10.0.0.2/8", c.migrated.ethernets[0].addresses[0]);
    try testing.expect(c.migrated.ethernets[0].gateway4 == null);
}

test "NP-05: static IPv6 beside IPv4 on one interface, merged into one entry" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const c = try parse(a.allocator(),
        \\auto eth0
        \\iface eth0 inet static
        \\    address 192.0.2.10/24
        \\    gateway 192.0.2.1
        \\iface eth0 inet6 static
        \\    address 2001:db8::10
        \\    netmask 64
        \\    gateway 2001:db8::1
        \\    dns-nameservers 2001:db8::53
        \\
    );
    try expectWritten(c.migrated,
        \\    eth0:
        \\      dhcp4: false
        \\      addresses: [192.0.2.10/24, 2001:db8::10/64]
        \\      routes:
        \\        - to: default
        \\          via: 192.0.2.1
        \\        - to: default
        \\          via: 2001:db8::1
        \\      nameservers:
        \\        addresses: [2001:db8::53]
        \\
    );
}

test "NP-05: a bond of two members by DHCP, with its parameters" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const c = try parse(a.allocator(),
        \\auto lo
        \\iface lo inet loopback
        \\iface eno1 inet manual
        \\    bond-master bond0
        \\iface eno2 inet manual
        \\    bond-master bond0
        \\auto bond0
        \\iface bond0 inet dhcp
        \\    bond-slaves none
        \\    bond-mode 802.3ad
        \\    bond-miimon 100
        \\    bond-lacp-rate fast
        \\    bond-xmit-hash-policy layer3+4
        \\iface bond0 inet6 auto
        \\
    );
    try expectWritten(c.migrated,
        \\    eno1:
        \\      dhcp4: false
        \\    eno2:
        \\      dhcp4: false
        \\  bonds:
        \\    bond0:
        \\      interfaces: [eno1, eno2]
        \\      parameters:
        \\        mode: 802.3ad
        \\        mii-monitor-interval: 100
        \\        lacp-rate: fast
        \\        transmit-hash-policy: layer3+4
        \\      dhcp4: true
        \\      dhcp6: true
        \\
    );
}

test "NP-05: a bridge with a static address over a bond named by bond-slaves" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const c = try parse(a.allocator(),
        \\iface eth0 inet manual
        \\iface eth1 inet manual
        \\iface bond0 inet manual
        \\    bond-slaves eth0 eth1
        \\    bond-mode active-backup
        \\    bond-primary eth0
        \\iface br0 inet static
        \\    bridge_ports bond0
        \\    bridge_stp off
        \\    bridge_fd 0
        \\    address 192.0.2.20/24
        \\
    );
    try expectWritten(c.migrated,
        \\    eth0:
        \\      dhcp4: false
        \\    eth1:
        \\      dhcp4: false
        \\  bonds:
        \\    bond0:
        \\      interfaces: [eth0, eth1]
        \\      parameters:
        \\        mode: active-backup
        \\        primary: eth0
        \\      dhcp4: false
        \\  bridges:
        \\    br0:
        \\      interfaces: [bond0]
        \\      parameters:
        \\        stp: false
        \\        forward-delay: 0
        \\      dhcp4: false
        \\      addresses: [192.0.2.20/24]
        \\
    );
}

test "NP-05: VLANs by dotted name and by vlan-raw-device; the link stays on DHCP" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const c = try parse(a.allocator(),
        \\iface eth0 inet dhcp
        \\iface eth0.10 inet dhcp
        \\iface vlan20 inet static
        \\    vlan-raw-device eth0
        \\    address 198.51.100.2/24
        \\
    );
    try expectWritten(c.migrated,
        \\    eth0:
        \\      dhcp4: true
        \\  vlans:
        \\    eth0.10:
        \\      id: 10
        \\      link: eth0
        \\      dhcp4: true
        \\    vlan20:
        \\      id: 20
        \\      link: eth0
        \\      dhcp4: false
        \\      addresses: [198.51.100.2/24]
        \\
    );
}

test "what is not covered is refused" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const arena = a.allocator();
    const unmigratable = [_][]const u8{
        // A bridge port the file does not configure.
        "iface br0 inet dhcp\n bridge_ports eth0\n",
        // manual on an interface that is no member and no link.
        "iface eth0 inet manual\n",
        "iface eth0 inet static\n up ip link\n",
        "iface eth0 inet static\n address 192.0.2.1/24\n mtu 9000\n",
        "source-directory /etc/x\n",
        "mapping eth0\n script /bin/x\n",
        "iface eth0 inet ppp\n",
        // One member in two bonds.
        "iface eth0 inet manual\niface b0 inet dhcp\n bond-slaves eth0\n" ++
            "iface b1 inet dhcp\n bond-slaves eth0\n",
        // A VLAN without an ID.
        "iface eth0 inet dhcp\niface lan inet dhcp\n vlan-raw-device eth0\n",
        // A member with an address of its own.
        "iface eth0 inet static\n address 192.0.2.1/24\n bond-master bond0\n" ++
            "iface bond0 inet dhcp\n bond-slaves none\n",
        "iface bond0 inet dhcp\n bond-slaves none\n bond-mode fastest\n",
    };
    for (unmigratable) |text| try testing.expectError(error.Unmigratable, parse(arena, text));
    try testing.expectError(error.BadName, parse(arena, "iface e;th0 inet dhcp\n"));
    const bad = [_][]const u8{
        "iface eth0 inet static\n address 999.1.1.1/24\n",
        "iface eth0 inet static\n address 10.0.0.1\n netmask 255.0.255.0\n",
        "iface eth0 inet6 static\n address 2001:db8::zz/64\n",
        "iface eth0 inet6 static\n address 2001:db8::1/129\n",
        "iface eth0 inet6 static\n address 2001:db8::1/64\n gateway 192.0.2.1\n",
    };
    for (bad) |text| try testing.expectError(error.BadAddress, parse(arena, text));
}
