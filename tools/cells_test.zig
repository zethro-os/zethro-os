// SPDX-License-Identifier: BSD-2-Clause
//! Unit tests of `cells.zig` (09-testing sec. 2, MX-11), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const cells = @import("cells.zig");

const testing = std.testing;

fn find(list: []const cells.Cell, name: []const u8) ?cells.Cell {
    var buf: [cells.max_name]u8 = undefined;
    for (list) |c| if (std.mem.eql(u8, c.name(&buf), name)) return c;
    return null;
}

test "the full matrix: 30 cells, 24 fresh and 6 from the previous release, names unique" {
    try testing.expectEqual(@as(usize, 30), cells.full.len);
    var fresh: usize = 0;
    var previous: usize = 0;
    for (cells.full, 0..) |c, i| {
        switch (c.path) {
            .fresh => fresh += 1,
            .previous => previous += 1,
            .update, .screens => return error.NotInFull,
        }
        // No desktop at 2 GiB.
        try testing.expect(!(c.edition == .desktop and c.memory_gib == 2));
        var a: [cells.max_name]u8 = undefined;
        for (cells.full[i + 1 ..]) |d| {
            var b: [cells.max_name]u8 = undefined;
            try testing.expect(!std.mem.eql(u8, c.name(&a), d.name(&b)));
        }
    }
    try testing.expectEqual(@as(usize, 24), fresh);
    try testing.expectEqual(@as(usize, 6), previous);
}

test "the screenshot cells: the plain DHCP server image, both firmwares, apart (MX-16)" {
    try testing.expectEqual(@as(usize, 2), cells.screens.len);
    try testing.expect(find(&cells.screens, "uefi-server-2g-plain-dhcp-screens") != null);
    try testing.expect(find(&cells.screens, "bios-server-2g-plain-dhcp-screens") != null);
    for (cells.screens) |c| try testing.expectEqual(cells.Path.screens, c.path);
    try testing.expectEqual(@as(usize, 35), cells.all.len);
    // MX-15: the nightly run and its report, the 30 then the screenshot cells.
    try testing.expectEqual(@as(usize, 32), cells.nightly.len);
    try testing.expectEqual(cells.Path.screens, cells.nightly[31].path);
}

test "the previous release's cells are those its two test images make (MX-12)" {
    for (cells.full) |c| if (c.path == .previous) {
        switch (c.edition) {
            .server => try testing.expect(c.encrypted and !c.static),
            .desktop => try testing.expect(!c.encrypted and c.static and c.memory_gib == 8),
        }
    };
    try testing.expect(find(&cells.full, "bios-server-8g-encrypted-dhcp-previous") != null);
    try testing.expect(find(&cells.full, "uefi-desktop-8g-plain-static-previous") != null);
    try testing.expect(find(&cells.full, "uefi-desktop-8g-plain-dhcp-previous") == null);
}

test "names: firmware, edition, memory, encryption, network, path (MX-11)" {
    var buf: [cells.max_name]u8 = undefined;
    const c: cells.Cell = .{
        .firmware = .uefi,
        .edition = .server,
        .memory_gib = 2,
        .encrypted = true,
        .static = false,
        .path = .fresh,
    };
    try testing.expectEqualStrings("uefi-server-2g-encrypted-dhcp-fresh", c.name(&buf));
    try testing.expectEqual(@as(u32, 2048), c.memoryMib());
    try testing.expectEqualStrings("encrypted-dhcp", c.variant());
    const d: cells.Cell = .{
        .firmware = .bios,
        .edition = .desktop,
        .memory_gib = 8,
        .encrypted = false,
        .static = true,
        .path = .fresh,
    };
    try testing.expectEqualStrings("bios-desktop-8g-plain-static-fresh", d.name(&buf));
    try testing.expectEqualStrings("plain-static", d.variant());
}

test "the quick matrix: two fresh cells of 09 sec. 2, in the full one, and the update cell" {
    var buf: [cells.max_name]u8 = undefined;
    try testing.expectEqual(@as(usize, 3), cells.quick.len);
    const server = "uefi-server-2g-encrypted-dhcp-fresh";
    try testing.expectEqualStrings(server, cells.quick[0].name(&buf));
    try testing.expectEqualStrings("bios-desktop-8g-plain-static-fresh", cells.quick[1].name(&buf));
    const update = "uefi-server-2g-encrypted-dhcp-update";
    try testing.expectEqualStrings(update, cells.quick[2].name(&buf));
    for (cells.quick[0..2]) |q| try testing.expect(find(&cells.full, q.name(&buf)) != null);
}

test "the eight variants of the test images (MX-13)" {
    try testing.expectEqual(@as(usize, 8), cells.images.len);
    try testing.expectEqualStrings("encrypted-dhcp", cells.images[0].variant());
}

test "each cell's port is its own, for three at once and more" {
    for (cells.full, 0..) |c, i| for (cells.full[i + 1 ..], i + 1..) |d, j| {
        try testing.expect(cells.port(i) != cells.port(j));
        _ = c;
        _ = d;
    };
    try testing.expectEqual(@as(u16, 10022), cells.port(0));
}
