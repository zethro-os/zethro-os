// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `zethro-di space` (03-installer IN-18): the largest free space of the units of question 5,
//! the installation medium left out, read from `/sys/block`; where the custom partitioning
//! entries propose, and the 20 GiB below which they refuse. Prints the unit and the size of
//! the gap in bytes; exit 1, with the plain sentence of the refusal, when it is too small.
//!
//! Invariants: a unit's name passes `disks.unitName` before it reaches a path (SC-01);
//! nothing is written but standard output and the error stream.

const std = @import("std");
const Io = std.Io;
const disks = @import("disks.zig");

/// A partition of a unit, in sectors of 512 bytes.
pub const Part = struct { start: u64, sectors: u64 };

/// IN-18: a gap, aligned to 1 MiB at both ends.
pub const Gap = struct { start: u64, sectors: u64 };

const align_sectors: u64 = 2048;
/// The backup GPT header and table at the end of a unit.
const tail_sectors: u64 = 34;
/// IN-18: the least free space the custom partitioning entries propose into.
pub const min_sectors: u64 = 20 * 1024 * 2048;

/// The largest gap of a unit of `total` sectors, the first MiB and the backup table kept; the
/// partitions need not be sorted. A gap of no sector has `sectors` 0.
pub fn largestGap(total: u64, parts: []const Part) Gap {
    var best: Gap = .{ .start = 0, .sectors = 0 };
    const end_all = (total -| tail_sectors) / align_sectors * align_sectors;
    var cursor: u64 = align_sectors;
    // Visit the partitions by start, without allocating: pick the least start at or past
    // the cursor's partition each time.
    var done: u64 = 0;
    while (true) {
        var next: ?Part = null;
        for (parts) |p| {
            if (p.start < done) continue;
            if (next == null or p.start < next.?.start) next = p;
        }
        const stop = if (next) |p| std.mem.alignBackward(u64, p.start, align_sectors) else end_all;
        const limit = @min(stop, end_all);
        if (limit > cursor and limit - cursor > best.sectors) {
            best = .{ .start = cursor, .sectors = limit - cursor };
        }
        const p = next orelse break;
        cursor = @max(cursor, std.mem.alignForward(u64, p.start + p.sectors, align_sectors));
        done = p.start + 1;
    }
    return best;
}

/// IN-18: whether the gap holds the custom partitioning entries' proposal.
pub fn enough(g: Gap) bool {
    return g.sectors >= min_sectors;
}

/// IN-18: the sentence of the refusal, the free space found and the 20 GB needed.
pub fn refusal(buf: []u8, found_bytes: u64) []const u8 {
    var size: [32]u8 = undefined;
    return std.fmt.bufPrint(
        buf,
        "The largest free space is {s}; Zethro OS needs 20 GB. Nothing was changed.",
        .{disks.sizeText(&size, found_bytes)},
    ) catch unreachable;
}

const max_parts = 256;

/// The partitions of `name` below `block`, by their `start` and `size` files.
fn readParts(io: Io, block: Io.Dir, name: []const u8, out: *[max_parts]Part) !usize {
    var dir = try block.openDir(io, name, .{ .iterate = true });
    defer dir.close(io);
    var n: usize = 0;
    var it = dir.iterate();
    while (try it.next(io)) |e| {
        if (e.kind != .directory or !std.mem.startsWith(u8, e.name, name)) continue;
        if (n == max_parts) return error.TooManyPartitions;
        var buf: [32]u8 = undefined;
        const start = try number(io, dir, e.name, "start", &buf);
        const size = try number(io, dir, e.name, "size", &buf);
        out[n] = .{ .start = start, .sectors = size };
        n += 1;
    }
    return n;
}

fn number(io: Io, dir: Io.Dir, part: []const u8, leaf: []const u8, buf: *[32]u8) !u64 {
    var path_buf: [96]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "{s}/{s}", .{ part, leaf });
    const text = try dir.readFile(io, path, buf);
    return std.fmt.parseUnsigned(u64, std.mem.trim(u8, text, " \n"), 10);
}

/// `zethro-di space`: `<unit> <bytes>` of the largest gap of every unit; exit 1 and the
/// sentence of the refusal on standard error when it is under 20 GiB or there is no unit.
pub fn command(arena: std.mem.Allocator, io: Io, w: *Io.Writer, e: *Io.Writer) !u8 {
    var sys = Io.Dir.cwd().openDir(io, "/sys", .{}) catch |err| {
        try e.print("zethro-di: space: /sys: {t}\n", .{err});
        return 1;
    };
    defer sys.close(io);
    const cwd = Io.Dir.cwd();
    const mounts = cwd.readFileAlloc(io, "/proc/mounts", arena, .limited(1 << 20)) catch "";
    const units = disks.list(arena, io, sys, mounts) catch |err| {
        try e.print("zethro-di: space: {t}\n", .{err});
        return 1;
    };
    var block = try sys.openDir(io, "block", .{});
    defer block.close(io);
    var best: Gap = .{ .start = 0, .sectors = 0 };
    var best_unit: []const u8 = "";
    var parts: [max_parts]Part = undefined;
    for (units) |u| {
        const n = readParts(io, block, u.name, &parts) catch |err| {
            try e.print("zethro-di: space: {s}: {t}\n", .{ u.name, err });
            return 1;
        };
        const g = largestGap(u.bytes / 512, parts[0..n]);
        if (g.sectors > best.sectors) {
            best = g;
            best_unit = u.name;
        }
    }
    var msg: [160]u8 = undefined;
    if (!enough(best)) {
        try e.print("{s}\n", .{refusal(&msg, best.sectors * 512)});
        return 1;
    }
    try w.print("/dev/{s} {d}\n", .{ best_unit, best.sectors * 512 });
    return 0;
}

test {
    _ = @import("space_test.zig");
}
