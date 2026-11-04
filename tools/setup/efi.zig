// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The UEFI boot entry of 03-installer IN-16 and ST-18: `efibootmgr`'s entries and order
//! read, and the plan that gives a system an entry `Zethro OS` first in `BootOrder` with the
//! entries labelled `debian` gone. Read by the step `grub` and by the doctor.
//!
//! Invariants: an entry number is four hexadecimal digits before it is an argument (SC-01).

const std = @import("std");

pub const label = "Zethro OS";
/// The loader grub-installer registers, Debian's signed shim (IN-16).
pub const loader = "\\EFI\\debian\\shimx64.efi";

pub const Entry = struct { num: []const u8, label: []const u8 };

fn hex4(s: []const u8) bool {
    if (s.len != 4) return false;
    for (s) |c| if (!std.ascii.isHex(c)) return false;
    return true;
}

/// The `BootXXXX` lines: the number, and the label up to its tab.
pub fn entries(arena: std.mem.Allocator, out: []const u8) ![]const Entry {
    var list: std.ArrayList(Entry) = .empty;
    var lines = std.mem.splitScalar(u8, out, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "Boot") or line.len < 9 or !hex4(line[4..8])) continue;
        const rest = std.mem.trimStart(u8, line[8..], "* ");
        const name = std.mem.trim(u8, std.mem.sliceTo(rest, '\t'), " ");
        try list.append(arena, .{ .num = line[4..8], .label = name });
    }
    return list.items;
}

/// `BootOrder`, its numbers in order.
pub fn order(arena: std.mem.Allocator, out: []const u8) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, out, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "BootOrder:")) continue;
        var nums = std.mem.tokenizeAny(u8, line["BootOrder:".len..], ", ");
        while (nums.next()) |n| if (hex4(n)) try list.append(arena, n);
    }
    return list.items;
}

pub const Plan = struct {
    /// No entry `Zethro OS` yet: make one, which `efibootmgr -c` puts first.
    create: bool,
    /// The entries labelled `debian`.
    remove: []const []const u8,
    /// `BootOrder` with the entry `Zethro OS` first, when it is there and not first.
    first: ?[]const u8,
};

pub fn plan(arena: std.mem.Allocator, out: []const u8) !Plan {
    const all = try entries(arena, out);
    var remove: std.ArrayList([]const u8) = .empty;
    var ours: ?[]const u8 = null;
    for (all) |e| {
        if (std.mem.eql(u8, e.label, "debian")) try remove.append(arena, e.num);
        if (std.mem.eql(u8, e.label, label) and ours == null) ours = e.num;
    }
    const first = if (ours) |n| try newOrder(arena, out, all, remove.items, n) else null;
    return .{ .create = ours == null, .remove = remove.items, .first = first };
}

/// ST-18, D10.12: `BootOrder` with `ours` first, then the old order's entries that exist
/// and are not removed; null when it is that already. A number no `BootXXXX` line names, a
/// ghost the firmware lists, is left out, as efibootmgr refuses an order that names one.
fn newOrder(
    arena: std.mem.Allocator,
    out: []const u8,
    all: []const Entry,
    removed: []const []const u8,
    ours: []const u8,
) !?[]const u8 {
    const o = try order(arena, out);
    var text: std.Io.Writer.Allocating = .init(arena);
    try text.writer.writeAll(ours);
    var kept: usize = 1;
    for (o) |x| {
        if (std.mem.eql(u8, x, ours) or !exists(all, x) or listed(removed, x)) continue;
        try text.writer.print(",{s}", .{x});
        kept += 1;
    }
    const same = o.len == kept and std.mem.eql(u8, o[0], ours);
    return if (same) null else text.written();
}

fn exists(all: []const Entry, num: []const u8) bool {
    for (all) |e| if (std.mem.eql(u8, e.num, num)) return true;
    return false;
}

fn listed(nums: []const []const u8, num: []const u8) bool {
    for (nums) |n| if (std.mem.eql(u8, n, num)) return true;
    return false;
}

pub fn settled(arena: std.mem.Allocator, out: []const u8) !bool {
    const p = try plan(arena, out);
    return !p.create and p.remove.len == 0 and p.first == null;
}

pub const Device = struct { disk: []const u8, part: []const u8 };

/// The disk and partition of `findmnt -n -o SOURCE /boot/efi`: `/dev/vda1`, `/dev/nvme0n1p1`.
pub fn espDevice(out: []const u8) ?Device {
    const src = std.mem.trim(u8, out, " \n");
    if (!std.mem.startsWith(u8, src, "/dev/")) return null;
    var i = src.len;
    while (i > 0 and std.ascii.isDigit(src[i - 1])) i -= 1;
    if (i == src.len or i == 0) return null;
    var disk = src[0..i];
    if (disk.len > 1 and disk[disk.len - 1] == 'p' and std.ascii.isDigit(disk[disk.len - 2]))
        disk = disk[0 .. disk.len - 1];
    return .{ .disk = disk, .part = src[i..] };
}

test {
    _ = @import("efi_test.zig");
}
