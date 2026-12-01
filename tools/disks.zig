// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `zethro-di disks` (03-installer IN-17): the storage units of question 5, read from
//! `/sys/block` and `/proc/mounts`, each with its model, bus and size, the unit that holds the
//! installation medium left out; printed as the two lines the installer's `db_subst` takes,
//! the values, then the descriptions.
//!
//! Invariants: a unit's name passes `unitName` before it reaches a path or the output, and a
//! model the allow-list of `model` (SC-01, SC-02); nothing is written but standard output.

const std = @import("std");
const Io = std.Io;

pub const Bus = enum {
    nvme,
    sata,
    usb,
    scsi,
    virtio,
    mmc,

    pub fn label(b: Bus) []const u8 {
        return switch (b) {
            .nvme => "NVMe",
            .sata => "SATA",
            .usb => "USB",
            .scsi => "SCSI",
            .virtio => "virtio",
            .mmc => "MMC",
        };
    }
};

pub const Unit = struct {
    name: []const u8,
    model: []const u8,
    bus: Bus,
    bytes: u64,
};

/// The longest model kept.
pub const max_model = 64;

fn digits(s: []const u8) bool {
    if (s.len == 0) return false;
    for (s) |c| if (!std.ascii.isDigit(c)) return false;
    return true;
}

fn lowers(s: []const u8) bool {
    if (s.len == 0) return false;
    for (s) |c| if (!std.ascii.isLower(c)) return false;
    return true;
}

/// IN-17: a whole unit, `nvme<n>n<n>`, `sd<letters>`, `vd<letters>` or `mmcblk<n>`.
pub fn unitName(name: []const u8) bool {
    if (std.mem.startsWith(u8, name, "nvme")) {
        const rest = name[4..];
        const n = std.mem.indexOfScalar(u8, rest, 'n') orelse return false;
        return digits(rest[0..n]) and digits(rest[n + 1 ..]);
    }
    if (std.mem.startsWith(u8, name, "sd") or std.mem.startsWith(u8, name, "vd"))
        return lowers(name[2..]);
    if (std.mem.startsWith(u8, name, "mmcblk")) return digits(name[6..]);
    return false;
}

/// The unit of a device path, itself or a partition: `/dev/sdb1` is `sdb`, `/dev/nvme0n1p2`
/// `nvme0n1`, `/dev/mmcblk0p1` `mmcblk0`.
pub fn unitOf(dev: []const u8) []const u8 {
    const name = std.fs.path.basename(dev);
    if (std.mem.startsWith(u8, name, "nvme") or std.mem.startsWith(u8, name, "mmcblk")) {
        if (std.mem.lastIndexOfScalar(u8, name, 'p')) |p| {
            if (p > 0 and std.ascii.isDigit(name[p - 1]) and digits(name[p + 1 ..]))
                return name[0..p];
        }
        return name;
    }
    var end = name.len;
    while (end > 0 and std.ascii.isDigit(name[end - 1])) end -= 1;
    // `sr0` is a whole unit with a number; `sdb1` a partition of `sdb`.
    if (std.mem.startsWith(u8, name, "sd") or std.mem.startsWith(u8, name, "vd"))
        return name[0..end];
    return name;
}

/// IN-17: the unit whose device is the source of `/cdrom`, the installation medium.
pub fn mediumUnit(mounts: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, mounts, '\n');
    while (lines.next()) |line| {
        var f = std.mem.tokenizeScalar(u8, line, ' ');
        const dev = f.next() orelse continue;
        const at = f.next() orelse continue;
        if (std.mem.eql(u8, at, "/cdrom") and std.mem.startsWith(u8, dev, "/dev/"))
            return unitOf(dev);
    }
    return null;
}

/// IN-17: the bus by the unit's name and, for `sd`, its device's path below `/sys/devices`.
pub fn busOf(name: []const u8, link: []const u8) Bus {
    if (std.mem.startsWith(u8, name, "nvme")) return .nvme;
    if (std.mem.startsWith(u8, name, "vd")) return .virtio;
    if (std.mem.startsWith(u8, name, "mmcblk")) return .mmc;
    if (std.mem.indexOf(u8, link, "/usb") != null) return .usb;
    if (std.mem.indexOf(u8, link, "/ata") != null) return .sata;
    return .scsi;
}

/// GB of 10^9 bytes with one decimal, rounded.
pub fn sizeText(buf: []u8, bytes: u64) []const u8 {
    const tenths = (bytes + 50_000_000) / 100_000_000;
    return std.fmt.bufPrint(buf, "{d}.{d} GB", .{ tenths / 10, tenths % 10 }) catch unreachable;
}

/// The model trimmed, each character off `[A-Za-z0-9 ._/()+-]` made `_`, at most
/// `max_model`; `unknown model` when nothing is left (SC-01).
pub fn model(buf: *[max_model]u8, raw: []const u8) []const u8 {
    const t = std.mem.trim(u8, raw, " \t\n\r");
    if (t.len == 0) return "unknown model";
    const n = @min(t.len, max_model);
    for (t[0..n], 0..) |c, i| {
        const ok = std.ascii.isAlphanumeric(c) or std.mem.indexOfScalar(u8, " ._/()+-", c) != null;
        buf[i] = if (ok) c else '_';
    }
    return buf[0..n];
}

/// A small file of the unit `name` below `block`, or null.
fn attr(
    arena: std.mem.Allocator,
    io: Io,
    block: Io.Dir,
    name: []const u8,
    leaf: []const u8,
) ?[]const u8 {
    const path = std.fmt.allocPrint(arena, "{s}/{s}", .{ name, leaf }) catch return null;
    return block.readFileAlloc(io, path, arena, .limited(4096)) catch null;
}

/// One unit of `block`, or null when it is read-only, of size 0 or unreadable.
fn readUnit(arena: std.mem.Allocator, io: Io, block: Io.Dir, name: []const u8) !?Unit {
    if (attr(arena, io, block, name, "ro")) |ro| if (std.mem.startsWith(u8, ro, "1")) return null;
    const size = attr(arena, io, block, name, "size") orelse return null;
    const trimmed = std.mem.trim(u8, size, " \n");
    const sectors = std.fmt.parseUnsigned(u64, trimmed, 10) catch return null;
    if (sectors == 0) return null;
    var link_buf: [4096]u8 = undefined;
    const n = block.readLink(io, name, &link_buf) catch 0;
    const leaf = if (std.mem.startsWith(u8, name, "mmcblk")) "device/name" else "device/model";
    const buf = try arena.create([max_model]u8);
    return .{
        .name = name,
        .model = model(buf, attr(arena, io, block, name, leaf) orelse ""),
        .bus = busOf(name, link_buf[0..n]),
        .bytes = sectors * 512,
    };
}

fn lessThan(_: void, a: Unit, b: Unit) bool {
    return std.mem.lessThan(u8, a.name, b.name);
}

/// IN-17: the units below `sys` (the root of sysfs), by name; the medium of `mounts`, a
/// read-only unit and a unit of size 0 left out.
pub fn list(arena: std.mem.Allocator, io: Io, sys: Io.Dir, mounts: []const u8) ![]Unit {
    var out: std.ArrayList(Unit) = .empty;
    const medium = mediumUnit(mounts);
    var block = try sys.openDir(io, "block", .{ .iterate = true });
    defer block.close(io);
    var it = block.iterate();
    while (try it.next(io)) |e| {
        if (!unitName(e.name)) continue;
        if (medium) |m| if (std.mem.eql(u8, m, e.name)) continue;
        const u = try readUnit(arena, io, block, try arena.dupe(u8, e.name)) orelse continue;
        try out.append(arena, u);
    }
    std.mem.sort(Unit, out.items, {}, lessThan);
    return out.items;
}

/// The values, `/dev/<name>`, then the descriptions, `<name>: <model>, <bus>, <size>`, each
/// list joined by `, ` with the commas inside a description escaped, as debconf's choices take
/// them.
pub fn writeChoices(w: *Io.Writer, units: []const Unit) Io.Writer.Error!void {
    for (units, 0..) |u, i| try w.print("{s}/dev/{s}", .{ if (i == 0) "" else ", ", u.name });
    try w.writeByte('\n');
    var buf: [32]u8 = undefined;
    for (units, 0..) |u, i| try w.print("{s}{s}: {s}\\, {s}\\, {s}", .{
        if (i == 0) "" else ", ", u.name, u.model, u.bus.label(), sizeText(&buf, u.bytes),
    });
    try w.writeByte('\n');
}

/// `zethro-di disks`: the choices of question 5 on standard output, from `sys` and
/// `proc/mounts` below `root`; exit 1 without a unit, or when either cannot be read, since
/// the medium is then not known and no unit may be offered (IN-17).
pub fn command(arena: std.mem.Allocator, io: Io, root: Io.Dir, w: *Io.Writer, e: *Io.Writer) !u8 {
    var sys = root.openDir(io, "sys", .{}) catch |err| {
        try e.print("zethro-di: disks: /sys: {t}\n", .{err});
        return 1;
    };
    defer sys.close(io);
    const mounts = root.readFileAlloc(io, "proc/mounts", arena, .limited(1 << 20)) catch |err| {
        try e.print("zethro-di: disks: /proc/mounts: {t}\n", .{err});
        return 1;
    };
    const units = list(arena, io, sys, mounts) catch |err| {
        try e.print("zethro-di: disks: {t}\n", .{err});
        return 1;
    };
    try writeChoices(w, units);
    return if (units.len == 0) 1 else 0;
}

/// `zethro-di disks`; null for any other command line.
pub fn dispatch(
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    e: *Io.Writer,
    argv: []const []const u8,
) !?u8 {
    if (argv.len != 2) return null;
    if (!std.mem.eql(u8, argv[1], "disks")) return null;
    var root = try Io.Dir.cwd().openDir(io, "/", .{});
    defer root.close(io);
    return try command(arena, io, root, w, e);
}

test {
    _ = @import("disks_test.zig");
}
