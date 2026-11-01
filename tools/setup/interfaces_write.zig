// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The netplan text of the migration of 06-network NP-01 and NP-05: the entries `parse` of
//! `interfaces.zig` gave, indented to follow the netplan file's own `ethernets`.
//!
//! Invariants: every value written passed the parser's allow-lists.

const std = @import("std");
const Io = std.Io;
const interfaces = @import("interfaces.zig");

const Static = interfaces.Static;
const Param = interfaces.Param;
const Migrated = interfaces.Migrated;
const Wifi = interfaces.Wifi;

fn list(w: *Io.Writer, items: []const []const u8) Io.Writer.Error!void {
    try w.writeByte('[');
    for (items, 0..) |d, i| try w.print("{s}{s}", .{ if (i > 0) ", " else "", d });
    try w.writeAll("]\n");
}

/// The addressing lines of one entry, indented under its name.
fn writeAddressing(w: *Io.Writer, s: Static) Io.Writer.Error!void {
    try w.print("      dhcp4: {}\n", .{s.dhcp4});
    if (s.dhcp6) try w.writeAll("      dhcp6: true\n");
    if (s.addresses.len > 0) {
        try w.writeAll("      addresses: ");
        try list(w, s.addresses);
    }
    if (s.gateway4 != null or s.gateway6 != null) try w.writeAll("      routes:\n");
    for ([_]?[]const u8{ s.gateway4, s.gateway6 }) |g| if (g) |via|
        try w.print("        - to: default\n          via: {s}\n", .{via});
    if (s.dns.len > 0) {
        try w.writeAll("      nameservers:\n        addresses: ");
        try list(w, s.dns);
    }
}

fn writeParams(w: *Io.Writer, params: []const Param) Io.Writer.Error!void {
    if (params.len == 0) return;
    try w.writeAll("      parameters:\n");
    for (params) |p| try w.print("        {s}: {s}\n", .{ p.key, p.value });
}

/// The netplan entries of `m`: the `ethernets` entries, indented to follow the file's own,
/// then the `bonds`, `bridges` and `vlans` sections.
pub fn write(w: *Io.Writer, m: Migrated) Io.Writer.Error!void {
    for (m.ethernets) |s| {
        try w.print("    {s}:\n", .{s.name});
        try writeAddressing(w, s);
    }
    if (m.bonds.len > 0) try w.writeAll("  bonds:\n");
    for (m.bonds) |b| {
        try w.print("    {s}:\n      interfaces: ", .{b.iface.name});
        try list(w, b.members);
        try writeParams(w, b.params);
        try writeAddressing(w, b.iface);
    }
    if (m.bridges.len > 0) try w.writeAll("  bridges:\n");
    for (m.bridges) |b| {
        try w.print("    {s}:\n      interfaces: ", .{b.iface.name});
        try list(w, b.ports);
        try writeParams(w, b.params);
        try writeAddressing(w, b.iface);
    }
    if (m.vlans.len > 0) try w.writeAll("  vlans:\n");
    for (m.vlans) |v| {
        try w.print("    {s}:\n      id: {d}\n      link: {s}\n", .{ v.iface.name, v.id, v.link });
        try writeAddressing(w, v.iface);
    }
}

/// A YAML double-quoted scalar; the parser let no control byte through.
fn quoted(w: *Io.Writer, s: []const u8) Io.Writer.Error!void {
    try w.writeByte('"');
    for (s) |b| {
        if (b == '"' or b == '\\') try w.writeByte('\\');
        try w.writeByte(b);
    }
    try w.writeByte('"');
}

/// NP-06: the `wifis` section, each interface's addressing and its one access point.
pub fn writeWifis(w: *Io.Writer, wifis: []const Wifi) Io.Writer.Error!void {
    if (wifis.len == 0) return;
    try w.writeAll("  wifis:\n");
    for (wifis) |x| {
        try w.print("    {s}:\n", .{x.iface.name});
        try writeAddressing(w, x.iface);
        try w.writeAll("      access-points:\n        ");
        try quoted(w, x.ssid);
        try w.writeAll(":\n          password: ");
        try quoted(w, x.psk);
        try w.writeByte('\n');
    }
}
