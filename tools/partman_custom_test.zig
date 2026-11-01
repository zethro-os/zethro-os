// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Tests of the custom partitioning entries' recipes (03-installer IN-01, IN-18): the EFI
//! system or BIOS boot partition and `/boot` of IN-01, then the rest of the unit free, or one
//! partition for encryption, on the disks IN-01 names.

const std = @import("std");
const partman = @import("partman.zig");

const testing = std.testing;
const mib = 1024 * 1024;

const Kind = enum { plain, crypto };

fn expectCustom(kind: Kind, firmware: partman.Firmware, disk_bytes: u64) !void {
    const source = switch (kind) {
        .plain => @embedFile("partman_custom_plain"),
        .crypto => @embedFile("partman_custom_crypto"),
    };
    const text = try partman.filter(testing.allocator, source, firmware);
    defer testing.allocator.free(text);
    const entries = try partman.parse(testing.allocator, text);
    defer testing.allocator.free(entries);
    const sizes = try partman.expand(testing.allocator, entries, disk_bytes / 1_000_000);
    defer testing.allocator.free(sizes);
    var total: u64 = 0;
    var boot = false;
    var crypt: u64 = 0;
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
        } else return error.UnexpectedEntry;
    }
    try testing.expect(boot);
    // No `/` and no swap: the user places them (IN-18).
    const free = disk_bytes - total * 1_000_000;
    switch (kind) {
        // The rest free, at least 8000 MB.
        .plain => try testing.expect(free >= disk_bytes - 2 * 1024 * mib),
        // The rest one partition for encryption, all but the rounding.
        .crypto => try testing.expect(crypt >= 8_000_000_000 and free < 64 * mib),
    }
}

test "IN-18: the custom partitioning recipes on 16 GiB to 8 TiB, UEFI and BIOS" {
    const gib: u64 = 1024 * 1024 * 1024;
    for ([_]u64{ 16 * gib, 32 * gib, 120 * gib, 256 * gib, 1024 * gib, 8 * 1024 * gib }) |disk| {
        for ([_]partman.Firmware{ .uefi, .bios }) |fw| {
            try expectCustom(.plain, fw, disk);
            try expectCustom(.crypto, fw, disk);
        }
    }
}
