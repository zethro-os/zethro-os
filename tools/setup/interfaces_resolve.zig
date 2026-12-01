// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The roles of the interfaces `interfaces.zig` read (06-network NP-05): bonds, bridges and
//! VLANs with their members and links; every member and link configured in the file, none in
//! two groups, `manual` only where an interface carries no address of its own by its role.

const std = @import("std");
const interfaces = @import("interfaces.zig");

const Rec = interfaces.Rec;
const Static = interfaces.Static;
const Param = interfaces.Param;
const Bond = interfaces.Bond;
const Bridge = interfaces.Bridge;
const Vlan = interfaces.Vlan;
const Wifi = interfaces.Wifi;
const Config = interfaces.Config;
const Error = interfaces.Error;
const find = interfaces.find;
const oneOf = interfaces.oneOf;
const bond_keys = interfaces.bond_keys;

/// The interfaces' roles: bonds, bridges and VLANs with their members and links, every
/// member and link configured in the file, none in two groups.
pub fn resolve(arena: std.mem.Allocator, recs: []const *Rec) Error!Config {
    var all: std.ArrayList([]const u8) = .empty;
    var ethernets: std.ArrayList(Static) = .empty;
    var bonds: std.ArrayList(Bond) = .empty;
    var bridges: std.ArrayList(Bridge) = .empty;
    var vlans: std.ArrayList(Vlan) = .empty;
    var wifis: std.ArrayList(Wifi) = .empty;
    var used: std.StringHashMapUnmanaged(void) = .empty;
    var links: std.StringHashMapUnmanaged(void) = .empty;
    for (recs) |r| {
        try all.append(arena, r.name);
        if (r.master) |m| {
            const b = find(recs, m) orelse return error.Unmigratable;
            if (b.slaves == null) b.slaves = .empty;
        }
    }
    try groupsOf(arena, recs, &used, &links, &bonds, &bridges, &vlans);
    for (recs) |r| {
        if (r.isBond() or r.ports != null or r.raw_device != null or dotted(r.name)) continue;
        const member = used.contains(r.name);
        if (r.ssid != null or r.psk != null) {
            try wifiOf(arena, r, member or links.contains(r.name), &wifis);
            continue;
        }
        if (member and (r.addressed() or r.v4 == .dhcp or r.v4 == .static or r.v6 != .none))
            return error.Unmigratable;
        const manual = r.v4 == .manual or r.v6 == .manual;
        if (manual and !member and !links.contains(r.name)) return error.Unmigratable;
        if (member or links.contains(r.name) or r.addressed())
            try ethernets.append(arena, addressing(r));
    }
    return .{ .names = all.items, .migrated = .{
        .ethernets = ethernets.items,
        .bonds = bonds.items,
        .bridges = bridges.items,
        .vlans = vlans.items,
        .wifis = wifis.items,
    } };
}

/// NP-06: both options, an address or DHCP, in no bond, bridge or VLAN.
fn wifiOf(arena: std.mem.Allocator, r: *Rec, grouped: bool, out: *std.ArrayList(Wifi)) Error!void {
    if (r.ssid == null or r.psk == null or grouped) return error.Unmigratable;
    if (r.v4 == .none and r.v6 == .none) return error.Unmigratable;
    try out.append(arena, .{ .iface = addressing(r), .ssid = r.ssid.?, .psk = r.psk.? });
}

/// The bonds, bridges and VLANs of `recs`, their members marked in `used` and their links in
/// `links`.
fn groupsOf(
    arena: std.mem.Allocator,
    recs: []const *Rec,
    used: *std.StringHashMapUnmanaged(void),
    links: *std.StringHashMapUnmanaged(void),
    bonds: *std.ArrayList(Bond),
    bridges: *std.ArrayList(Bridge),
    vlans: *std.ArrayList(Vlan),
) Error!void {
    for (recs) |r| {
        const kinds = @as(u8, @intFromBool(r.isBond())) + @intFromBool(r.ports != null) +
            @intFromBool(r.raw_device != null or vlanId(r.name) != null and dotted(r.name));
        if (kinds > 1) return error.Unmigratable;
        if (r.hasBondOptions() and !r.isBond()) return error.Unmigratable;
        if ((r.stp != null or r.fd != null) and r.ports == null) return error.Unmigratable;
        if (r.isBond()) {
            var members = r.slaves.?;
            for (recs) |m| if (m.master) |name| if (std.mem.eql(u8, name, r.name) and
                !oneOf(m.name, members.items)) try members.append(arena, m.name);
            try claim(arena, recs, used, members.items);
            var params: std.ArrayList(Param) = .empty;
            for (bond_keys, r.bond) |k, v| if (v) |value|
                try params.append(arena, .{ .key = k[1], .value = value });
            try bonds.append(arena, .{
                .iface = addressing(r),
                .members = members.items,
                .params = params.items,
            });
        } else if (r.ports) |ports| {
            try claim(arena, recs, used, ports.items);
            var params: std.ArrayList(Param) = .empty;
            if (r.stp) |stp| try params.append(arena, .{
                .key = "stp",
                .value = if (stp) "true" else "false",
            });
            if (r.fd) |fd| try params.append(arena, .{ .key = "forward-delay", .value = fd });
            try bridges.append(arena, .{
                .iface = addressing(r),
                .ports = ports.items,
                .params = params.items,
            });
        } else if (r.raw_device != null or dotted(r.name)) {
            const dot = std.mem.lastIndexOfScalar(u8, r.name, '.');
            const link = r.raw_device orelse r.name[0..dot.?];
            if (find(recs, link) == null) return error.Unmigratable;
            const id = vlanId(r.name) orelse return error.Unmigratable;
            try links.put(arena, link, {});
            try vlans.append(arena, .{ .iface = addressing(r), .id = id, .link = link });
        }
    }
}

/// Marks `members` as in a group; each must be configured and in no other group.
fn claim(
    arena: std.mem.Allocator,
    recs: []const *Rec,
    used: *std.StringHashMapUnmanaged(void),
    members: []const []const u8,
) Error!void {
    for (members) |m| {
        if (find(recs, m) == null or used.contains(m)) return error.Unmigratable;
        try used.put(arena, m, {});
    }
}

/// A name `<link>.<digits>`.
pub fn dotted(name: []const u8) bool {
    const dot = std.mem.lastIndexOfScalar(u8, name, '.') orelse return false;
    return dot > 0 and vlanId(name) != null;
}

/// The VLAN ID of a name: the digits after its last dot, or after `vlan`; 1 to 4094.
fn vlanId(name: []const u8) ?u16 {
    const digits = if (std.mem.lastIndexOfScalar(u8, name, '.')) |d|
        name[d + 1 ..]
    else if (std.mem.startsWith(u8, name, "vlan"))
        name[4..]
    else
        return null;
    const n = std.fmt.parseUnsigned(u16, digits, 10) catch return null;
    return if (n >= 1 and n <= 4094) n else null;
}

fn addressing(r: *const Rec) Static {
    return .{
        .name = r.name,
        .dhcp4 = r.v4 == .dhcp,
        .dhcp6 = r.v6 == .dhcp or r.v6 == .auto,
        .addresses = r.addresses.items,
        .gateway4 = r.gateway4,
        .gateway6 = r.gateway6,
        .dns = r.dns.items,
    };
}
