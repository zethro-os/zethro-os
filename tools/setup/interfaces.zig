// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The migration of 06-network NP-01 and NP-05: reads Debian's `/etc/network/interfaces` and
//! gives the netplan entries for what it configured, so the netplan file takes over. Covered:
//! DHCP and SLAAC (the default of the netplan file already covers a plain interface), static
//! IPv4 and IPv6 with `address`, `netmask`, `gateway` and `dns-nameservers`, bonds, bridges
//! and VLANs with the options NP-05 names, and a Wi-Fi interface with `wpa-ssid` and `wpa-psk`
//! (NP-06). Anything else (hooks, `mapping`, other methods and options) is refused, so the
//! step stops and the file stays as it is.
//!
//! Invariants: an interface name passes the allow-list of the kernel's names (SC-02);
//! addresses are written only after they parsed; every option value written is one of a
//! fixed set or a number that parsed.

const std = @import("std");
const Io = std.Io;

pub const max_ifaces = 32;

/// One entry of netplan's `ethernets`, or the addressing of a bond, bridge or VLAN.
pub const Static = struct {
    name: []const u8,
    dhcp4: bool = false,
    dhcp6: bool = false,
    /// Each with its prefix length, IPv4 first, e.g. `192.0.2.10/24`.
    addresses: []const []const u8 = &.{},
    gateway4: ?[]const u8 = null,
    gateway6: ?[]const u8 = null,
    dns: []const []const u8 = &.{},
};

pub const Param = struct { key: []const u8, value: []const u8 };

pub const Bond = struct { iface: Static, members: []const []const u8, params: []const Param };
pub const Bridge = struct { iface: Static, ports: []const []const u8, params: []const Param };
pub const Vlan = struct { iface: Static, id: u16, link: []const u8 };
/// NP-06: a Wi-Fi interface and its one network; the PSK is never logged.
pub const Wifi = struct { iface: Static, ssid: []const u8, psk: []const u8 };

/// What the netplan file gets beside its catch-all entries.
pub const Migrated = struct {
    ethernets: []const Static = &.{},
    bonds: []const Bond = &.{},
    bridges: []const Bridge = &.{},
    vlans: []const Vlan = &.{},
    /// NP-06: written to their own file, `zethro-wifi.yaml`, mode 0600.
    wifis: []const Wifi = &.{},
};

pub const Config = struct {
    /// Interfaces other than `lo` that the file configured.
    names: []const []const u8,
    migrated: Migrated,

    /// True when the file configures nothing but `lo`.
    pub fn empty(c: Config) bool {
        return c.names.len == 0;
    }
};

pub const Error = error{ OutOfMemory, Unmigratable, BadName, BadAddress };

const Method = enum { none, dhcp, auto, static, manual };

/// Bond options of NP-05 in the order netplan's `parameters` are written.
pub const bond_keys = [_][2][]const u8{
    .{ "bond-mode", "mode" },
    .{ "bond-miimon", "mii-monitor-interval" },
    .{ "bond-lacp-rate", "lacp-rate" },
    .{ "bond-xmit-hash-policy", "transmit-hash-policy" },
    .{ "bond-primary", "primary" },
};
const bond_modes = [_][]const u8{
    "balance-rr",  "active-backup", "balance-xor", "broadcast", "802.3ad", "balance-tlb",
    "balance-alb",
};
const hash_policies = [_][]const u8{ "layer2", "layer2+3", "layer3+4", "encap2+3", "encap3+4" };

/// Everything the file says of one interface, over its `iface` stanzas.
pub const Rec = struct {
    name: []const u8,
    v4: Method = .none,
    v6: Method = .none,
    addresses: std.ArrayList([]const u8) = .empty,
    gateway4: ?[]const u8 = null,
    gateway6: ?[]const u8 = null,
    dns: std.ArrayList([]const u8) = .empty,
    slaves: ?std.ArrayList([]const u8) = null,
    master: ?[]const u8 = null,
    bond: [bond_keys.len]?[]const u8 = @splat(null),
    ports: ?std.ArrayList([]const u8) = null,
    stp: ?bool = null,
    fd: ?[]const u8 = null,
    raw_device: ?[]const u8 = null,
    ssid: ?[]const u8 = null,
    psk: ?[]const u8 = null,

    pub fn isBond(r: Rec) bool {
        return r.slaves != null;
    }

    pub fn hasBondOptions(r: Rec) bool {
        for (r.bond) |b| if (b != null) return true;
        return false;
    }

    pub fn addressed(r: Rec) bool {
        return r.addresses.items.len > 0;
    }
};

/// The stanza being read: its interface, family and the static address so far.
const Stanza = struct {
    rec: *Rec,
    inet6: bool,
    method: Method,
    address: ?[]const u8 = null,
    netmask: ?[]const u8 = null,
};

/// Parses the file. Slices borrow from `text`, except what is built in `arena`.
pub fn parse(arena: std.mem.Allocator, text: []const u8) Error!Config {
    var recs: std.ArrayList(*Rec) = .empty;
    var cur: ?Stanza = null;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (line.len == 0 or line[0] == '#') continue;
        var words = std.mem.tokenizeAny(u8, line, " \t");
        const key = words.next().?;
        if (std.mem.eql(u8, key, "iface")) {
            if (cur) |s| try finish(arena, s);
            cur = try start(arena, &recs, &words);
        } else if (std.mem.eql(u8, key, "auto") or std.mem.startsWith(u8, key, "allow-")) {
            while (words.next()) |n| if (!validName(n)) return error.BadName;
        } else if (std.mem.eql(u8, key, "source")) {
            const arg = words.next() orelse return error.Unmigratable;
            if (!std.mem.eql(u8, arg, "/etc/network/interfaces.d/*")) return error.Unmigratable;
        } else if (cur) |*s| {
            try option(arena, s, key, &words);
        } else return error.Unmigratable;
    }
    if (cur) |s| try finish(arena, s);
    if (recs.items.len > max_ifaces) return error.Unmigratable;
    return resolve(arena, recs.items);
}

pub fn find(recs: []const *Rec, name: []const u8) ?*Rec {
    for (recs) |r| if (std.mem.eql(u8, r.name, name)) return r;
    return null;
}

fn start(
    arena: std.mem.Allocator,
    recs: *std.ArrayList(*Rec),
    words: *std.mem.TokenIterator(u8, .any),
) Error!?Stanza {
    const name = words.next() orelse return error.Unmigratable;
    if (!validName(name)) return error.BadName;
    const family = words.next() orelse return error.Unmigratable;
    const method_text = words.next() orelse return error.Unmigratable;
    if (words.next() != null) return error.Unmigratable;
    const inet = std.mem.eql(u8, family, "inet");
    if (!inet and !std.mem.eql(u8, family, "inet6")) return error.Unmigratable;
    if (inet and std.mem.eql(u8, method_text, "loopback")) {
        if (!std.mem.eql(u8, name, "lo")) return error.Unmigratable;
        return null;
    }
    const method = std.meta.stringToEnum(Method, method_text) orelse return error.Unmigratable;
    if (method == .none or (inet and method == .auto)) return error.Unmigratable;
    const rec = find(recs.items, name) orelse blk: {
        const r = try arena.create(Rec);
        r.* = .{ .name = name };
        try recs.append(arena, r);
        break :blk r;
    };
    const slot = if (inet) &rec.v4 else &rec.v6;
    if (slot.* != .none) return error.Unmigratable;
    slot.* = method;
    return .{ .rec = rec, .inet6 = !inet, .method = method };
}

pub fn one(words: *std.mem.TokenIterator(u8, .any)) Error![]const u8 {
    const v = words.next() orelse return error.Unmigratable;
    if (words.next() != null) return error.Unmigratable;
    return v;
}

fn names(
    arena: std.mem.Allocator,
    words: *std.mem.TokenIterator(u8, .any),
) Error!std.ArrayList([]const u8) {
    var out: std.ArrayList([]const u8) = .empty;
    const first = words.next() orelse return error.Unmigratable;
    if (std.mem.eql(u8, first, "none")) {
        if (words.next() != null) return error.Unmigratable;
        return out;
    }
    var v: ?[]const u8 = first;
    while (v) |n| : (v = words.next()) {
        if (!validName(n)) return error.BadName;
        try out.append(arena, n);
    }
    return out;
}

fn option(
    arena: std.mem.Allocator,
    s: *Stanza,
    key: []const u8,
    words: *std.mem.TokenIterator(u8, .any),
) Error!void {
    const r = s.rec;
    const static_keys = [_][]const u8{ "address", "netmask", "gateway", "dns-nameservers" };
    for (static_keys) |k| if (std.mem.eql(u8, key, k) and s.method != .static)
        return error.Unmigratable;
    if (std.mem.eql(u8, key, "address")) {
        if (s.address != null) return error.Unmigratable;
        s.address = try one(words);
    } else if (std.mem.eql(u8, key, "netmask")) {
        s.netmask = try one(words);
    } else if (std.mem.eql(u8, key, "gateway")) {
        const g = try one(words);
        try checkAddress(g, s.inet6);
        if (s.inet6) r.gateway6 = g else r.gateway4 = g;
    } else if (std.mem.eql(u8, key, "dns-nameservers")) {
        var v: ?[]const u8 = words.next() orelse return error.Unmigratable;
        while (v) |a| : (v = words.next()) {
            checkAddress(a, false) catch try checkAddress(a, true);
            try r.dns.append(arena, a);
        }
    } else if (std.mem.eql(u8, key, "bond-slaves")) {
        if (r.slaves != null) return error.Unmigratable;
        r.slaves = try names(arena, words);
    } else if (std.mem.eql(u8, key, "bond-master")) {
        const m = try one(words);
        if (!validName(m)) return error.BadName;
        r.master = m;
    } else if (std.mem.eql(u8, key, "bridge_ports") or std.mem.eql(u8, key, "bridge-ports")) {
        if (r.ports != null) return error.Unmigratable;
        r.ports = try names(arena, words);
    } else if (std.mem.eql(u8, key, "bridge_stp") or std.mem.eql(u8, key, "bridge-stp")) {
        const v = try one(words);
        const on = oneOf(v, &.{ "on", "yes", "true" });
        if (!on and !oneOf(v, &.{ "off", "no", "false" })) return error.Unmigratable;
        r.stp = on;
    } else if (std.mem.eql(u8, key, "bridge_fd") or std.mem.eql(u8, key, "bridge-fd")) {
        const v = try one(words);
        const n = std.fmt.parseUnsigned(u8, v, 10) catch return error.Unmigratable;
        if (n > 30) return error.Unmigratable;
        r.fd = v;
    } else if (std.mem.eql(u8, key, "wpa-ssid") or std.mem.eql(u8, key, "wpa-psk")) {
        try wpa(s, key, words.rest());
    } else if (std.mem.eql(u8, key, "vlan-raw-device") or std.mem.eql(u8, key, "vlan_raw_device")) {
        const v = try one(words);
        if (!validName(v)) return error.BadName;
        r.raw_device = v;
    } else {
        for (bond_keys, 0..) |b, i| if (std.mem.eql(u8, key, b[0])) {
            r.bond[i] = try bondValue(i, try one(words));
            return;
        };
        return error.Unmigratable;
    }
}

/// NP-06: the SSID, the rest of its line, 1 to 32 bytes and no control byte; the PSK, 8 to
/// 63 printable ASCII characters or 64 hexadecimal digits; each once, on an `inet` stanza.
fn wpa(s: *Stanza, key: []const u8, value: []const u8) Error!void {
    if (s.inet6 or s.method == .manual) return error.Unmigratable;
    for (value) |b| if (b < 0x20 or b == 0x7f) return error.Unmigratable;
    if (std.mem.eql(u8, key, "wpa-ssid")) {
        if (s.rec.ssid != null or value.len == 0 or value.len > 32) return error.Unmigratable;
        s.rec.ssid = value;
        return;
    }
    if (s.rec.psk != null) return error.Unmigratable;
    const hex = value.len == 64 and for (value) |b| {
        if (!std.ascii.isHex(b)) break false;
    } else true;
    const phrase = value.len >= 8 and value.len <= 63 and for (value) |b| {
        if (b >= 0x80) break false;
    } else true;
    if (!hex and !phrase) return error.Unmigratable;
    s.rec.psk = value;
}

pub fn oneOf(v: []const u8, set: []const []const u8) bool {
    for (set) |x| if (std.mem.eql(u8, v, x)) return true;
    return false;
}

/// The value of bond option `i` as netplan takes it.
fn bondValue(i: usize, v: []const u8) Error![]const u8 {
    switch (i) {
        0 => {
            if (oneOf(v, &bond_modes)) return v;
            const n = std.fmt.parseUnsigned(u8, v, 10) catch return error.Unmigratable;
            return if (n < bond_modes.len) bond_modes[n] else error.Unmigratable;
        },
        1 => {
            const n = std.fmt.parseUnsigned(u32, v, 10) catch return error.Unmigratable;
            return if (n <= 1_000_000) v else error.Unmigratable;
        },
        2 => {
            if (oneOf(v, &.{ "slow", "0" })) return "slow";
            if (oneOf(v, &.{ "fast", "1" })) return "fast";
            return error.Unmigratable;
        },
        3 => return if (oneOf(v, &hash_policies)) v else error.Unmigratable,
        else => return if (validName(v)) v else error.BadName,
    }
}

/// The stanza's static address with its prefix length, after the address and mask parsed.
fn finish(arena: std.mem.Allocator, maybe: ?Stanza) Error!void {
    const s = maybe orelse return;
    if (s.method != .static) return;
    const addr = s.address orelse return error.Unmigratable;
    const slash = std.mem.indexOfScalar(u8, addr, '/');
    const host = if (slash) |i| addr[0..i] else addr;
    try checkAddress(host, s.inet6);
    const max: u8 = if (s.inet6) 128 else 32;
    const bits: u8 = if (slash) |i| blk: {
        if (s.netmask != null) return error.BadAddress;
        break :blk std.fmt.parseUnsigned(u8, addr[i + 1 ..], 10) catch return error.BadAddress;
    } else if (s.netmask) |m| blk: {
        if (s.inet6) break :blk std.fmt.parseUnsigned(u8, m, 10) catch return error.BadAddress;
        break :blk try maskBits(m);
    } else return error.BadAddress;
    if (bits > max) return error.BadAddress;
    try s.rec.addresses.append(arena, try std.fmt.allocPrint(arena, "{s}/{d}", .{ host, bits }));
}

fn checkAddress(text: []const u8, inet6: bool) Error!void {
    if (inet6) {
        _ = std.Io.net.Ip6Address.parse(text, 0) catch return error.BadAddress;
    } else _ = try ip4(text);
}

/// The roles of the interfaces read (`interfaces_resolve.zig`).
const resolve = @import("interfaces_resolve.zig").resolve;

/// Kernel interface names: 1 to 15 bytes of `[A-Za-z0-9_.-]`.
pub fn validName(n: []const u8) bool {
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
fn maskBits(s: []const u8) Error!u8 {
    const m = try ip4(s);
    const bits: u8 = @intCast(@popCount(m));
    const want: u32 = if (bits == 0) 0 else ~@as(u32, 0) << @intCast(32 - @as(u32, bits));
    if (m != want) return error.BadAddress;
    return bits;
}

/// The netplan entries of `m` (`interfaces_write.zig`).
pub const write = @import("interfaces_write.zig").write;
/// NP-06: the `wifis` section of `zethro-wifi.yaml` (`interfaces_write.zig`).
pub const writeWifis = @import("interfaces_write.zig").writeWifis;

/// The file NP-01 leaves: loopback only.
pub const loopback =
    \\# Managed by zethro-setup; rule NP-01; the network is configured in /etc/netplan/zethro.yaml
    \\auto lo
    \\iface lo inet loopback
    \\
;

test {
    _ = @import("interfaces_test.zig");
    _ = @import("interfaces_wifi_test.zig");
}
