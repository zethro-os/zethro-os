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
    var names: std.ArrayList([]const u8) = .empty;
    var statics: std.ArrayList(Static) = .empty;
    var cur: ?Stanza = null;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (line.len == 0 or line[0] == '#') continue;
        var words = std.mem.tokenizeAny(u8, line, " \t");
        const key = words.next().?;
        if (std.mem.eql(u8, key, "iface")) {
            if (cur) |s| try s.finish(arena, &statics);
            cur = try Stanza.start(&words);
            if (!cur.?.loopback) try addName(arena, &names, cur.?.name);
        } else if (std.mem.eql(u8, key, "auto") or std.mem.startsWith(u8, key, "allow-")) {
            while (words.next()) |n| {
                if (!validName(n)) return error.BadName;
            }
        } else if (std.mem.eql(u8, key, "source")) {
            const arg = words.next() orelse return error.Unmigratable;
            if (!std.mem.eql(u8, arg, "/etc/network/interfaces.d/*")) return error.Unmigratable;
        } else if (cur) |*s| {
            try s.option(arena, key, &words);
        } else return error.Unmigratable;
    }
    if (cur) |s| try s.finish(arena, &statics);
    if (names.items.len > max_ifaces) return error.Unmigratable;
    return .{ .names = names.items, .statics = statics.items };
}

fn addName(arena: std.mem.Allocator, names: *std.ArrayList([]const u8), n: []const u8) !void {
    for (names.items) |o| if (std.mem.eql(u8, o, n)) return;
    try names.append(arena, n);
}

/// One `iface` stanza and the options read so far.
const Stanza = struct {
    name: []const u8,
    loopback: bool = false,
    static: bool = false,
    address: ?[]const u8 = null,
    netmask: ?u6 = null,
    gateway: ?[]const u8 = null,
    dns: std.ArrayList([]const u8) = .empty,

    fn start(words: *std.mem.TokenIterator(u8, .any)) Error!Stanza {
        const name = words.next() orelse return error.Unmigratable;
        if (!validName(name)) return error.BadName;
        const family = words.next() orelse return error.Unmigratable;
        const method = words.next() orelse return error.Unmigratable;
        if (words.next() != null) return error.Unmigratable;
        const inet = std.mem.eql(u8, family, "inet");
        const inet6 = std.mem.eql(u8, family, "inet6");
        if (inet and std.mem.eql(u8, method, "loopback") and std.mem.eql(u8, name, "lo"))
            return .{ .name = name, .loopback = true };
        if (inet and std.mem.eql(u8, method, "dhcp")) return .{ .name = name };
        if (inet6 and (std.mem.eql(u8, method, "dhcp") or std.mem.eql(u8, method, "auto")))
            return .{ .name = name };
        if (inet and std.mem.eql(u8, method, "static")) return .{ .name = name, .static = true };
        return error.Unmigratable;
    }

    fn option(
        s: *Stanza,
        arena: std.mem.Allocator,
        key: []const u8,
        words: *std.mem.TokenIterator(u8, .any),
    ) Error!void {
        if (!s.static) return error.Unmigratable;
        const value = words.next() orelse return error.Unmigratable;
        if (std.mem.eql(u8, key, "address")) {
            s.address = value;
        } else if (std.mem.eql(u8, key, "netmask")) {
            s.netmask = try maskBits(value);
        } else if (std.mem.eql(u8, key, "gateway")) {
            _ = try ip4(value);
            s.gateway = value;
        } else if (std.mem.eql(u8, key, "dns-nameservers")) {
            var v: ?[]const u8 = value;
            while (v) |a| : (v = words.next()) {
                _ = try ip4(a);
                try s.dns.append(arena, a);
            }
            return;
        } else return error.Unmigratable;
        if (words.next() != null) return error.Unmigratable;
    }

    fn finish(s: Stanza, arena: std.mem.Allocator, statics: *std.ArrayList(Static)) Error!void {
        if (!s.static) return;
        const addr = s.address orelse return error.Unmigratable;
        const slash = std.mem.indexOfScalar(u8, addr, '/');
        const host = if (slash) |i| addr[0..i] else addr;
        _ = try ip4(host);
        const bits: u6 = if (slash) |i| blk: {
            if (s.netmask != null) return error.BadAddress;
            const n = std.fmt.parseUnsigned(u6, addr[i + 1 ..], 10) catch return error.BadAddress;
            break :blk n;
        } else s.netmask orelse return error.BadAddress;
        if (bits > 32) return error.BadAddress;
        try statics.append(arena, .{
            .name = s.name,
            .address = try std.fmt.allocPrint(arena, "{s}/{d}", .{ host, bits }),
            .gateway = s.gateway,
            .dns = s.dns.items,
        });
    }
};

/// Kernel interface names: 1 to 15 bytes of `[A-Za-z0-9_.-]`.
fn validName(n: []const u8) bool {
    if (n.len == 0 or n.len > 15) return false;
    for (n) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "_.-", c) == null)
        return false;
    return true;
}

/// A dotted IPv4 address, four decimal octets.
fn ip4(s: []const u8) Error!u32 {
    var out: u32 = 0;
    var parts = std.mem.splitScalar(u8, s, '.');
    var n: usize = 0;
    while (parts.next()) |p| : (n += 1) {
        if (n == 4 or p.len == 0 or p.len > 3) return error.BadAddress;
        const v = std.fmt.parseUnsigned(u8, p, 10) catch return error.BadAddress;
        out = out << 8 | v;
    }
    if (n != 4) return error.BadAddress;
    return out;
}

/// The prefix length of a contiguous netmask.
fn maskBits(s: []const u8) Error!u6 {
    const m = try ip4(s);
    const bits: u6 = @intCast(@popCount(m));
    const want: u32 = if (bits == 0) 0 else ~@as(u32, 0) << @intCast(32 - @as(u32, bits));
    if (m != want) return error.BadAddress;
    return bits;
}

/// The netplan `ethernets` entries of the static interfaces, indented for the file.
pub fn writeStatics(w: *Io.Writer, statics: []const Static) Io.Writer.Error!void {
    for (statics) |s| {
        try w.print(
            "    {s}:\n      dhcp4: false\n      addresses: [{s}]\n",
            .{ s.name, s.address },
        );
        if (s.gateway) |g| try w.print(
            "      routes:\n        - to: default\n          via: {s}\n",
            .{g},
        );
        if (s.dns.len > 0) {
            try w.writeAll("      nameservers:\n        addresses: [");
            for (s.dns, 0..) |d, i| try w.print("{s}{s}", .{ if (i > 0) ", " else "", d });
            try w.writeAll("]\n");
        }
    }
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
    try testing.expectEqual(@as(usize, 0), c.migrated.ethernets.len);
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
