// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Tests of the custom partitioning entries' recipes (03-installer IN-01, IN-18): the EFI
//! system or BIOS boot partition and `/boot` of IN-01, then swap and `/`, or one partition for
//! encryption, in the free space of 20 GiB and more (D10.17, H-31).

const std = @import("std");
const partman = @import("partman.zig");

const testing = std.testing;
const mib = 1024 * 1024;

const Kind = enum { plain, crypto };

/// The `$lvmok{ }` lines are the encrypted volume's, left out of the free-space pass by
/// `$defaultignore{ }`: the 2 GiB swap and `/` of the default path (IN-01). They go to
/// `volumes`, the others to `kept`; returns how many volumes.
fn splitVolumes(
    parsed: []const partman.Entry,
    kept: *std.ArrayList(partman.Entry),
    volumes: *[2]partman.Entry,
) !usize {
    var n: usize = 0;
    for (parsed) |e| {
        if (!e.lvm) {
            try kept.append(testing.allocator, e);
            continue;
        }
        if (n == volumes.len) return error.UnexpectedEntry;
        volumes[n] = e;
        n += 1;
    }
    return n;
}

fn expectCustom(kind: Kind, firmware: partman.Firmware, disk_bytes: u64) !void {
    const source = switch (kind) {
        .plain => @embedFile("partman_custom_plain"),
        .crypto => @embedFile("partman_custom_crypto"),
    };
    const text = try partman.filter(testing.allocator, source, firmware);
    defer testing.allocator.free(text);
    const parsed = try partman.parse(testing.allocator, text);
    defer testing.allocator.free(parsed);
    var volumes: [2]partman.Entry = undefined;
    var kept: std.ArrayList(partman.Entry) = .empty;
    defer kept.deinit(testing.allocator);
    const n_volumes = try splitVolumes(parsed, &kept, &volumes);
    const entries = kept.items;
    try testing.expectEqual(if (kind == .crypto) @as(usize, 2) else 0, n_volumes);
    if (kind == .crypto) {
        try testing.expectEqualStrings("swap", volumes[0].role);
        try testing.expectEqual(@as(u64, 2148), volumes[0].min);
        try testing.expectEqualStrings("/", volumes[1].role);
        // The partition for encryption holds both.
        try testing.expect(volumes[0].min + volumes[1].min <= 10_200);
    }
    const sizes = try partman.expand(testing.allocator, entries, disk_bytes / 1_000_000);
    defer testing.allocator.free(sizes);
    var total: u64 = 0;
    var boot = false;
    var crypt: u64 = 0;
    var root: u64 = 0;
    var swap: u64 = 0;
    for (entries, sizes) |e, mb| {
        const bytes = mb * 1_000_000;
        total += mb;
        try testing.expect(!e.lvm);
        if (std.mem.eql(u8, e.role, "efi")) {
            try testing.expect(firmware == .uefi and bytes >= 513 * mib and bytes < 514 * mib);
        } else if (std.mem.eql(u8, e.role, "biosgrub")) {
            try testing.expect(firmware == .bios and bytes <= 2 * mib);
        } else if (std.mem.eql(u8, e.role, "/boot")) {
            try testing.expect(bytes >= 1024 * mib and bytes < 1025 * mib);
            boot = true;
        } else if (std.mem.eql(u8, e.role, "crypto")) {
            try testing.expect(kind == .crypto);
            crypt = bytes;
        } else if (std.mem.eql(u8, e.role, "swap")) {
            try testing.expect(kind == .plain and bytes >= 2048 * mib and bytes < 2049 * mib);
            swap = bytes;
        } else if (std.mem.eql(u8, e.role, "/")) {
            try testing.expect(kind == .plain);
            root = bytes;
        } else return error.UnexpectedEntry;
    }
    try testing.expect(boot);
    const free = disk_bytes - total * 1_000_000;
    switch (kind) {
        // Swap and `/`, the rest of the free space, at least 8000 MB.
        .plain => try testing.expect(swap > 0 and root >= 8_000_000_000 and free < 64 * mib),
        // The rest one partition for encryption, all but the rounding; `/` goes on it later.
        .crypto => try testing.expect(crypt >= 10_200_000_000 and free < 64 * mib),
    }
}

test "IN-18: the recipes never reuse a partition that exists, the EFI system partition included" {
    const recipes = [_][]const u8{
        @embedFile("partman_custom_plain"), @embedFile("partman_custom_crypto"),
    };
    for (recipes) |r| {
        try testing.expect(std.mem.indexOf(u8, r, "$reusemethod{") == null);
        try testing.expect(std.mem.indexOf(u8, r, "uefi: 538 538 538 free") != null);
    }
}

test "IN-18: the custom partitioning recipes in 20 GiB to 8 TiB of free space, UEFI and BIOS" {
    const gib: u64 = 1024 * 1024 * 1024;
    const sizes = [_]u64{ 20, 29, 32, 120, 256, 1024, 8192 };
    for (sizes) |size| {
        const disk = size * gib;
        for ([_]partman.Firmware{ .uefi, .bios }) |fw| {
            try expectCustom(.plain, fw, disk);
            try expectCustom(.crypto, fw, disk);
        }
    }
}
