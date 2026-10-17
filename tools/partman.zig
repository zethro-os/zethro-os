// SPDX-License-Identifier: BSD-2-Clause
//! The partition recipe of 03-installer IN-01: `conf/preseed/partman.recipe` filtered for one
//! firmware, parsed, and sized the way partman-auto sizes it, so the layout can be tested
//! against the disks it must accept without running the installer.
//!
//! Source format: partman's expert recipe, plus `#` comment lines and a `uefi:` or `bios:`
//! prefix on the first line of an entry that belongs to one firmware only. The filtered text
//! is what the image carries for `partman-auto/expert_recipe_file`.
//!
//! The sizing model follows `expand_scheme` of partman-auto 177 (`lib/recipes.sh`), V from
//! the udeb on the base image: sizes are MB of 10^6 bytes; every entry starts at its minimum;
//! the free space above the minima is shared by `(priority - min)` factors, in integer
//! arithmetic, until no entry passes its maximum.

const std = @import("std");

pub const Firmware = enum { uefi, bios };

/// One recipe entry; `max` is null for -1 (no maximum). Strings borrow from the source.
pub const Entry = struct {
    min: u64,
    priority: u64,
    max: ?u64,
    fs: []const u8,
    /// The `mountpoint{ }` value, or the `method{ }` value when there is no mount point.
    role: []const u8,
    lvm: bool,
};

pub const Error = error{ OutOfMemory, BadRecipe };

/// The recipe text for `firmware`: comments dropped, the other firmware's entries dropped,
/// prefixes removed. Owned by the caller.
pub fn filter(gpa: std.mem.Allocator, source: []const u8, firmware: Firmware) Error![]u8 {
    _ = gpa;
    _ = source;
    _ = firmware;
    return error.BadRecipe;
}

/// Parses filtered recipe text: a `name ::` header, then entries ending in ` .`.
pub fn parse(gpa: std.mem.Allocator, recipe: []const u8) Error![]Entry {
    _ = gpa;
    _ = recipe;
    return error.BadRecipe;
}

/// Sizes in MB for a disk of `disk_mb`, in entry order; error.BadRecipe when the minima do
/// not fit. Owned by the caller.
pub fn expand(gpa: std.mem.Allocator, entries: []const Entry, disk_mb: u64) Error![]u64 {
    _ = gpa;
    _ = entries;
    _ = disk_mb;
    return error.BadRecipe;
}

const testing = std.testing;

const sample =
    \\# SPDX-License-Identifier: BSD-2-Clause
    \\# comment
    \\zethro ::
    \\
    \\uefi: 537 537 537 free
    \\	$iflabel{ gpt } $reusemethod{ } method{ efi } format{ } .
    \\bios: 1 1 1 free
    \\	$iflabel{ gpt } $reusemethod{ } method{ biosgrub } .
    \\1074 1074 1074 ext4
    \\	method{ format } format{ } use_filesystem{ } filesystem{ ext4 } mountpoint{ /boot } .
    \\2148 2148 2148 linux-swap
    \\	$lvmok{ } method{ swap } format{ } .
    \\8000 10000 -1 ext4
    \\	$lvmok{ } method{ format } format{ } use_filesystem{ } filesystem{ ext4 } mountpoint{ / } .
;

test "filter keeps the entries of one firmware and drops comments" {
    const uefi = try filter(testing.allocator, sample, .uefi);
    defer testing.allocator.free(uefi);
    try testing.expect(std.mem.indexOf(u8, uefi, "method{ efi }") != null);
    try testing.expect(std.mem.indexOf(u8, uefi, "biosgrub") == null);
    try testing.expect(std.mem.indexOf(u8, uefi, "uefi:") == null);
    try testing.expect(std.mem.indexOf(u8, uefi, "#") == null);
    try testing.expect(std.mem.startsWith(u8, uefi, "zethro ::"));
    const bios = try filter(testing.allocator, sample, .bios);
    defer testing.allocator.free(bios);
    try testing.expect(std.mem.indexOf(u8, bios, "method{ biosgrub }") != null);
    try testing.expect(std.mem.indexOf(u8, bios, "efi }") == null);
}

test "parse reads sizes, file system, role and LVM flag" {
    const text = try filter(testing.allocator, sample, .uefi);
    defer testing.allocator.free(text);
    const entries = try parse(testing.allocator, text);
    defer testing.allocator.free(entries);
    try testing.expectEqual(@as(usize, 4), entries.len);
    try testing.expectEqualStrings("efi", entries[0].role);
    try testing.expectEqual(@as(?u64, 537), entries[0].max);
    try testing.expectEqualStrings("/boot", entries[1].role);
    try testing.expect(!entries[1].lvm);
    try testing.expectEqualStrings("swap", entries[2].role);
    try testing.expect(entries[2].lvm);
    try testing.expectEqualStrings("/", entries[3].role);
    try testing.expectEqual(@as(?u64, null), entries[3].max);
    try testing.expectEqualStrings("ext4", entries[3].fs);
}

test "parse refuses a malformed recipe" {
    try testing.expectError(error.BadRecipe, parse(testing.allocator, "zethro ::\n537 x 537 free .\n"));
    try testing.expectError(error.BadRecipe, parse(testing.allocator, "zethro ::\n1 1 1 free method{ efi }\n"));
    try testing.expectError(error.BadRecipe, parse(testing.allocator, "537 537 537 free .\n"));
}

test "expand follows partman: fixed entries stay, the rest goes to the open one" {
    const entries = [_]Entry{
        .{ .min = 500, .priority = 500, .max = 500, .fs = "free", .role = "efi", .lvm = false },
        .{ .min = 1000, .priority = 2000, .max = 1500, .fs = "ext4", .role = "/boot", .lvm = false },
        .{ .min = 1000, .priority = 3000, .max = null, .fs = "ext4", .role = "/", .lvm = true },
    };
    const sizes = try expand(testing.allocator, &entries, 10_000);
    defer testing.allocator.free(sizes);
    // Factors (prio - min) 0, 1000, 2000 of 7500 MB above the minima: /boot reaches its
    // maximum, the next round gives the rest to /.
    try testing.expectEqualSlices(u64, &.{ 500, 1500, 8000 }, sizes);
    try testing.expectError(error.BadRecipe, expand(testing.allocator, &entries, 2000));
}

/// IN-01: the layout on the disks the recipe must accept, 16 GiB to 8 TiB, both firmwares.
fn expectLayout(firmware: Firmware, disk_bytes: u64) !void {
    const source = @embedFile("partman_recipe");
    const text = try filter(testing.allocator, source, firmware);
    defer testing.allocator.free(text);
    const entries = try parse(testing.allocator, text);
    defer testing.allocator.free(entries);
    const sizes = try expand(testing.allocator, entries, disk_bytes / 1_000_000);
    defer testing.allocator.free(sizes);
    const mib = 1024 * 1024;
    var root: u64 = 0;
    for (entries, sizes) |e, mb| {
        const bytes = mb * 1_000_000;
        if (std.mem.eql(u8, e.role, "efi")) {
            try testing.expect(firmware == .uefi and bytes >= 512 * mib and bytes < 513 * mib);
        } else if (std.mem.eql(u8, e.role, "biosgrub")) {
            try testing.expect(firmware == .bios and bytes >= 1 * mib / 2 and bytes <= 2 * mib);
        } else if (std.mem.eql(u8, e.role, "/boot")) {
            try testing.expect(!e.lvm and bytes >= 1024 * mib and bytes < 1025 * mib);
        } else if (std.mem.eql(u8, e.role, "swap")) {
            try testing.expect(e.lvm and bytes >= 2048 * mib and bytes < 2049 * mib);
        } else if (std.mem.eql(u8, e.role, "/")) {
            try testing.expect(e.lvm and std.mem.eql(u8, e.fs, "ext4"));
            root = bytes;
        } else return error.UnexpectedEntry;
    }
    var total: u64 = 0;
    for (sizes) |mb| total += mb;
    try testing.expect(total * 1_000_000 <= disk_bytes);
    // `/` takes all but the fixed partitions and the rounding of the integer shares.
    try testing.expect(root + 4 * 1024 * mib >= disk_bytes - 64 * mib);
}

test "IN-01: 16 GiB, 256 GiB and 8 TiB disks on UEFI and BIOS" {
    const gib: u64 = 1024 * 1024 * 1024;
    for ([_]u64{ 16 * gib, 256 * gib, 8 * 1024 * gib }) |disk| {
        try expectLayout(.uefi, disk);
        try expectLayout(.bios, disk);
    }
}
