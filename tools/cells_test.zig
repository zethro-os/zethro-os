// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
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
            .update, .screens, .custom, .options => return error.NotInFull,
            .keep, .hand, .back, .language => return error.NotInFull,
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

test "the screenshot cells: the plain DHCP image, the server on both firmwares, the desktop" {
    // MX-16; from D10.1 the desktop's on UEFI.
    try testing.expectEqual(@as(usize, 3), cells.screens.len);
    try testing.expect(find(&cells.screens, "uefi-server-2g-plain-dhcp-screens") != null);
    try testing.expect(find(&cells.screens, "bios-server-2g-plain-dhcp-screens") != null);
    try testing.expect(find(&cells.screens, "uefi-desktop-8g-plain-dhcp-screens") != null);
    for (cells.screens) |c| try testing.expectEqual(cells.Path.screens, c.path);
    try testing.expectEqual(@as(usize, 50), cells.all.len);
    // MX-15: the nightly run and its report, the 30, the screenshot cells, from D10.10 the
    // custom cells, the options cell.
    try testing.expectEqual(@as(usize, 42), cells.nightly.len);
    try testing.expectEqual(cells.Path.screens, cells.nightly[32].path);
    try testing.expectEqual(cells.Path.custom, cells.nightly[33].path);
    try testing.expectEqual(cells.Path.custom, cells.nightly[34].path);
    try testing.expectEqual(cells.Path.options, cells.nightly[35].path);
    try testing.expectEqual(cells.Path.keep, cells.nightly[36].path);
    try testing.expectEqual(cells.Path.keep, cells.nightly[37].path);
    try testing.expectEqual(cells.Path.hand, cells.nightly[38].path);
    try testing.expectEqual(cells.Path.back, cells.nightly[39].path);
    try testing.expectEqual(cells.Path.language, cells.nightly[40].path);
    try testing.expectEqual(cells.Path.language, cells.nightly[41].path);
}

test "the keep and hand cells: the server at 2 GiB on UEFI, DHCP (MX-20)" {
    var buf: [cells.max_name]u8 = undefined;
    try testing.expectEqual(@as(usize, 4), cells.keep.len);
    try testing.expectEqualStrings("uefi-server-2g-encrypted-dhcp-keep", cells.keep[0].name(&buf));
    try testing.expectEqualStrings("uefi-server-2g-plain-dhcp-keep", cells.keep[1].name(&buf));
    // The image is the fresh cells' variant: no image of its own.
    try testing.expectEqualStrings("encrypted-dhcp", cells.keep[0].variant());
    try testing.expectEqualStrings("plain-dhcp", cells.keep[1].variant());
    try testing.expectEqualStrings("uefi-server-2g-encrypted-dhcp-hand", cells.keep[2].name(&buf));
    try testing.expectEqualStrings("encrypted-dhcp", cells.keep[2].variant());
    // H-43: the partitioner entered again after the base system.
    try testing.expectEqualStrings("uefi-server-2g-encrypted-dhcp-back", cells.keep[3].name(&buf));
}

test "the options cell: the server at 8 GiB, plain, DHCP, its own image variant (MX-17)" {
    var buf: [cells.max_name]u8 = undefined;
    try testing.expectEqual(@as(usize, 1), cells.options.len);
    const c = cells.options[0];
    try testing.expectEqualStrings("uefi-server-8g-plain-dhcp-options", c.name(&buf));
    try testing.expectEqualStrings("plain-dhcp-options", c.variant());
    try testing.expect(find(&cells.full, "uefi-server-8g-plain-dhcp-options") == null);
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

test "the quick matrix: two fresh cells, the four entries' screens, the update cell" {
    var buf: [cells.max_name]u8 = undefined;
    try testing.expectEqual(@as(usize, 8), cells.quick.len);
    const server = "uefi-server-2g-encrypted-dhcp-fresh";
    try testing.expectEqualStrings(server, cells.quick[0].name(&buf));
    try testing.expectEqualStrings("bios-desktop-8g-plain-static-fresh", cells.quick[1].name(&buf));
    for (cells.quick[0..2]) |q| try testing.expect(find(&cells.full, q.name(&buf)) != null);
    // 09 sec. 2, D10.10: the four entries, the disk question and the partition menu.
    const names = [_][]const u8{
        "uefi-server-2g-plain-dhcp-screens", "uefi-desktop-8g-plain-dhcp-screens",
        "uefi-server-2g-plain-dhcp-custom",  "uefi-desktop-8g-plain-dhcp-custom",
    };
    for (names, cells.quick[2..6]) |n, q| try testing.expectEqualStrings(n, q.name(&buf));
    for (names[0..2]) |n| try testing.expect(find(&cells.screens, n) != null);
    for (names[2..4]) |n| try testing.expect(find(&cells.custom, n) != null);
    // MX-20: the keep cell of H-31, the encrypted one, before the update cell.
    try testing.expectEqualStrings("uefi-server-2g-encrypted-dhcp-keep", cells.quick[6].name(&buf));
    // MX-10: the update cell last.
    const update = "uefi-server-2g-encrypted-dhcp-update";
    try testing.expectEqualStrings(update, cells.quick[7].name(&buf));
}

test "the custom cells: the plain DHCP images of both editions, on UEFI (MX-16)" {
    try testing.expectEqual(@as(usize, 2), cells.custom.len);
    for (cells.custom) |c| {
        try testing.expectEqual(cells.Path.custom, c.path);
        try testing.expectEqualStrings("plain-dhcp", c.variant());
        try testing.expectEqual(cells.Firmware.uefi, c.firmware);
    }
    try testing.expectEqual(cells.Edition.server, cells.custom[0].edition);
    try testing.expectEqual(cells.Edition.desktop, cells.custom[1].edition);
}

test "the nine variants of the test images, the ninth the options' (MX-13, MX-17)" {
    try testing.expectEqual(@as(usize, 9), cells.images.len);
    try testing.expectEqualStrings("encrypted-dhcp", cells.images[0].variant());
    const last = cells.images[8];
    try testing.expect(last.options and last.edition == .server);
    try testing.expectEqualStrings("plain-dhcp-options", last.variant());
    for (cells.images[0..8]) |i| try testing.expect(!i.options);
}

test "each cell's port is its own, for three at once and more" {
    for (cells.full, 0..) |c, i| for (cells.full[i + 1 ..], i + 1..) |d, j| {
        try testing.expect(cells.port(i) != cells.port(j));
        _ = c;
        _ = d;
    };
    try testing.expectEqual(@as(u16, 10022), cells.port(0));
}

test "MX-07: at most four cells at once" {
    try testing.expectEqual(@as(usize, 4), cells.at_once);
}

test "MX-07: a cell claims its guest's memory, its edition's disk limit and 1024 MiB" {
    const server: cells.Cell = .{
        .firmware = .uefi,
        .edition = .server,
        .memory_gib = 2,
        .encrypted = false,
        .static = false,
        .path = .fresh,
    };
    try testing.expectEqual(@as(u64, 2048 + 2560 + 1024), cells.claimMib(server));
    var desktop = server;
    desktop.edition = .desktop;
    desktop.memory_gib = 8;
    try testing.expectEqual(@as(u64, 8192 + 6144 + 1024), cells.claimMib(desktop));
    // Four of the largest claims fit the build machine's 62 GiB (E, D10.4).
    var most: u64 = 0;
    for (cells.nightly) |c| most = @max(most, cells.claimMib(c));
    try testing.expect(4 * most <= 62 * 1024);
}

test "MX-18: every UEFI fresh cell runs the doctor after its real reboot" {
    var buf: [cells.max_name]u8 = undefined;
    var n: usize = 0;
    for (cells.full) |c| {
        if (c.firmware != .uefi or c.path != .fresh) continue;
        const path = try std.fmt.allocPrint(testing.allocator, "tests/matrix/{s}.expect", .{
            c.name(&buf),
        });
        defer testing.allocator.free(path);
        const limit: std.Io.Limit = .limited(1 << 20);
        const text = try std.Io.Dir.cwd().readFileAlloc(testing.io, path, testing.allocator, limit);
        defer testing.allocator.free(text);
        const reboot = std.mem.lastIndexOf(u8, text, "include reboot-").?;
        const efi = std.mem.indexOf(u8, text[reboot..], "include reboot-efi\n");
        try testing.expect(efi != null);
        n += 1;
    }
    try testing.expectEqual(@as(usize, 12), n);
}

test "the language cells: one per edition, the plain DHCP image, on UEFI (MX-21)" {
    var buf: [cells.max_name]u8 = undefined;
    try testing.expectEqual(@as(usize, 2), cells.language.len);
    try testing.expectEqualStrings(
        "uefi-server-2g-plain-dhcp-language",
        cells.language[0].name(&buf),
    );
    try testing.expectEqualStrings(
        "uefi-desktop-8g-plain-dhcp-language",
        cells.language[1].name(&buf),
    );
    for (cells.language) |c| try testing.expectEqualStrings("plain-dhcp", c.variant());
}
