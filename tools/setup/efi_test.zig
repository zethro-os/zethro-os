// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `efi.zig` (03-installer IN-16, ST-18): `efibootmgr`'s entries and order,
//! and what stage 2 does to them.

const std = @import("std");
const efi = @import("efi.zig");

const testing = std.testing;

const installed =
    "BootCurrent: 0003\nTimeout: 0 seconds\nBootOrder: 0003,0001,0000\n" ++
    "Boot0000* UiApp\tFvVol(7cb8bdc9)\n" ++
    "Boot0001* UEFI QEMU HARDDISK QM00001 \tPciRoot(0x0)\n" ++
    "Boot0003* debian\tHD(1,GPT,48be76fc,0x800,0x100000)/\\EFI\\debian\\shimx64.efi\n";

test "entries and order as efibootmgr prints them" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const e = try efi.entries(a.allocator(), installed);
    try testing.expectEqual(@as(usize, 3), e.len);
    try testing.expectEqualStrings("0003", e[2].num);
    try testing.expectEqualStrings("debian", e[2].label);
    try testing.expectEqualStrings("UEFI QEMU HARDDISK QM00001", e[1].label);
    const o = try efi.order(a.allocator(), installed);
    try testing.expectEqual(@as(usize, 3), o.len);
    try testing.expectEqualStrings("0003", o[0]);
}

test "plan: a system without the entry gets it, debian removed (ST-18)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const p = try efi.plan(a.allocator(), installed);
    try testing.expect(p.create);
    try testing.expectEqual(@as(usize, 1), p.remove.len);
    try testing.expectEqualStrings("0003", p.remove[0]);
    try testing.expect(p.first == null);
}

test "plan: the entry present but not first is moved first; settled when first" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const later = "BootOrder: 0001,0004\nBoot0001* UiApp\tFv\nBoot0004* Zethro OS\tHD(1)\n";
    const p = try efi.plan(a.allocator(), later);
    try testing.expect(!p.create);
    try testing.expectEqual(@as(usize, 0), p.remove.len);
    try testing.expectEqualStrings("0004,0001", p.first.?);
    const done = "BootOrder: 0004,0001\nBoot0001* UiApp\tFv\nBoot0004* Zethro OS\tHD(1)\n";
    try testing.expect(try efi.settled(a.allocator(), done));
    try testing.expect(!try efi.settled(a.allocator(), later));
    try testing.expect(!try efi.settled(a.allocator(), installed));
}

test "espDevice: disk and partition of findmnt's source" {
    const d = efi.espDevice("/dev/vda1\n").?;
    try testing.expectEqualStrings("/dev/vda", d.disk);
    try testing.expectEqualStrings("1", d.part);
    const n = efi.espDevice("/dev/nvme0n1p1\n").?;
    try testing.expectEqualStrings("/dev/nvme0n1", n.disk);
    try testing.expectEqualStrings("1", n.part);
    try testing.expect(efi.espDevice("") == null);
    try testing.expect(efi.espDevice("/dev/mapper/x\n") == null);
}

// The test host's firmware (D10.12 item 1): BootOrder names 2002 and 2004, which no line has.
const ghosts =
    "BootOrder: 2002,0001,2004,0004\nBoot0001* UiApp\tFv\n" ++
    "Boot0004* Zethro OS\tHD(1)\nBoot0005* debian\tHD(1)\n";

test "plan: ghosts of BootOrder are dropped, Zethro first, the rest in their old order" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const p = try efi.plan(a.allocator(), ghosts);
    try testing.expect(!p.create);
    try testing.expectEqualStrings("0004,0001", p.first.?);
    try testing.expect(!try efi.settled(a.allocator(), ghosts));
}

test "plan: an entry that exists and a ghost, Zethro already first, still drops the ghost" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const first = "BootOrder: 0004,2002,0001\nBoot0001* UiApp\tFv\nBoot0004* Zethro OS\tHD(1)\n";
    const p = try efi.plan(a.allocator(), first);
    try testing.expectEqualStrings("0004,0001", p.first.?);
    const clean = "BootOrder: 0004,0001\nBoot0001* UiApp\tFv\nBoot0004* Zethro OS\tHD(1)\n";
    try testing.expect(try efi.settled(a.allocator(), clean));
}

test "plan: an entry removed as debian is not in the new order" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const text = "BootOrder: 0005,0001,0004\nBoot0001* UiApp\tFv\n" ++
        "Boot0004* Zethro OS\tHD(1)\nBoot0005* debian\tHD(1)\n";
    const p = try efi.plan(a.allocator(), text);
    try testing.expectEqualStrings("0005", p.remove[0]);
    try testing.expectEqualStrings("0004,0001", p.first.?);
}
