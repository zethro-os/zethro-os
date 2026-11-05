// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Tests of the kept-layout cell's disk and verdict (09-testing MX-20, 03-installer IN-18).

const std = @import("std");
const layout = @import("layout.zig");

const testing = std.testing;
const mib: u64 = 2048;
const gib: u64 = 1024 * mib;

test "MX-20: the four partitions are aligned, in the order recovery, ESP, NTFS, recovery" {
    const f = layout.fixed;
    try testing.expectEqual(@as(usize, 4), f.len);
    for (f) |e| try testing.expect(e.first % mib == 0 and (e.last + 1) % mib == 0);
    try testing.expectEqualSlices(u8, &layout.guid_recovery, &f[0].kind);
    try testing.expectEqualSlices(u8, &layout.guid_esp, &f[1].kind);
    try testing.expectEqualSlices(u8, &layout.guid_basic, &f[2].kind);
    try testing.expectEqualSlices(u8, &layout.guid_recovery, &f[3].kind);
    for (f[0..3], f[1..4]) |a, b| try testing.expect(a.last < b.first);
    // The gap is the one of H-31 or larger, and the check of IN-18 (20 GiB) passes on it.
    const g = layout.gap();
    try testing.expect(g.last - g.first + 1 >= 29 * gib);
    try testing.expect(f[3].last < layout.total - 33);
}

test "MX-20: a type GUID is stored with its first three fields little endian" {
    // C12A7328-F81F-11D2-BA4B-00A0C93EC93B, as on a disk: 28 73 2A C1 1F F8 D2 11 BA 4B ...
    const want = [_]u8{
        0x28, 0x73, 0x2A, 0xC1, 0x1F, 0xF8, 0xD2, 0x11,
        0xBA, 0x4B, 0x00, 0xA0, 0xC9, 0x3E, 0xC9, 0x3B,
    };
    try testing.expectEqualSlices(u8, &want, &layout.guid_esp);
}

test "MX-20: the primary tables parse back to the four entries; the checksum is checked" {
    var head: [34 * layout.sector]u8 = undefined;
    layout.primary(&head, &layout.fixed);
    const got = try layout.parse(testing.allocator, head[layout.sector..]);
    defer testing.allocator.free(got);
    try testing.expectEqual(@as(usize, 4), got.len);
    for (got, layout.fixed) |a, b| {
        try testing.expectEqual(b.first, a.first);
        try testing.expectEqual(b.last, a.last);
        try testing.expectEqualSlices(u8, &b.kind, &a.kind);
    }
    head[layout.sector * 2 + 40] ^= 1;
    try testing.expectError(error.BadGpt, layout.parse(testing.allocator, head[layout.sector..]));
    try testing.expectEqual(@as(u8, 0xEE), head[446 + 4]);
    try testing.expect(head[510] == 0x55 and head[511] == 0xAA);
}

fn verdict(after: []const layout.Entry, changed: ?usize) !layout.Verdict {
    var sum: [4][32]u8 = @splat(@splat(7));
    var after_sum = sum;
    if (changed) |i| after_sum[i][0] ^= 1;
    sum = sum;
    return layout.judge(testing.allocator, after, after_sum, sum);
}

fn newPart(first: u64, last: u64, kind: layout.Guid) layout.Entry {
    return .{ .kind = kind, .first = first, .last = last };
}

fn newEsp() layout.Entry {
    const g = layout.gap();
    return newPart(g.first, g.first + 512 * mib - 1, layout.guid_esp);
}

fn rest() [2]layout.Entry {
    const g = layout.gap();
    return .{
        newPart(g.first + 512 * mib, g.first + 513 * mib + 1 * gib - 1, layout.guid_basic),
        newPart(g.first + 513 * mib + 1 * gib, g.last - 1 * gib, layout.guid_basic),
    };
}

test "MX-20: a change in any field of an entry is named, the type, the bounds, the attributes" {
    var was: [layout.header_sectors * layout.sector]u8 = undefined;
    layout.primary(&was, &layout.fixed);
    const entries = was[2 * layout.sector ..];
    var now = was;
    const copy = now[2 * layout.sector ..];
    try testing.expect(layout.changedEntry(entries, copy) == null);
    // Attribute bytes of entry 2, past the type, GUID and bounds.
    copy[layout.entry_size + 48] = 1;
    try testing.expectEqual(@as(?usize, 2), layout.changedEntry(entries, copy));
    copy[layout.entry_size + 48] = 0;
    // The last byte of the name of entry 4.
    copy[4 * layout.entry_size - 1] = 1;
    try testing.expectEqual(@as(?usize, 4), layout.changedEntry(entries, copy));
}

test "IN-18: the verdict passes: the four as they were, one new EFI system partition and the rest" {
    const all = layout.fixed ++ [_]layout.Entry{ newEsp(), rest()[0], rest()[1] };
    try testing.expectEqual(@as(layout.Verdict, null), try verdict(&all, null));
}

fn expectWhy(entries: []const layout.Entry, changed: ?usize, part: []const u8) !void {
    const why = (try verdict(entries, changed)).?;
    defer testing.allocator.free(why);
    try testing.expect(std.mem.indexOf(u8, why, part) != null);
}

test "IN-18: the verdict names what is wrong" {
    const ok = layout.fixed ++ [_]layout.Entry{ newEsp(), rest()[0], rest()[1] };
    // The data of an existing partition changed, the EFI system partition's among them.
    try expectWhy(&ok, 2, "data of partition 3");
    try expectWhy(&ok, 1, "data of partition 2");
    // An existing partition moved.
    var moved = ok;
    moved[0].last -= mib;
    try expectWhy(&moved, null, "partition 1 was changed");
    // A new partition over an existing one.
    var over = ok;
    over[4].first = layout.fixed[2].first;
    try expectWhy(&over, null, "outside the gap");
    // No new EFI system partition, and two.
    const none = layout.fixed ++ [_]layout.Entry{ rest()[0], rest()[1] };
    try expectWhy(&none, null, "no new EFI system partition");
    const g = layout.gap();
    const extra = newPart(g.last - 1 * gib + 1, g.last, layout.guid_esp);
    const two = ok ++ [_]layout.Entry{extra};
    try expectWhy(&two, null, "more than one new EFI system partition");
    // Nothing installed.
    try expectWhy(&layout.fixed, null, "4 partitions after");
}

test "MX-20: build writes a qcow2 and the four digests (needs mkfs.vfat and qemu-img)" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(testing.io, ".", testing.allocator);
    defer testing.allocator.free(dir);
    const disk = try std.fmt.allocPrint(testing.allocator, "{s}/disk.qcow2", .{dir});
    defer testing.allocator.free(disk);
    layout.build(testing.allocator, testing.io, dir, disk) catch |err| switch (err) {
        error.FileNotFound => return error.SkipZigTest,
        else => return err,
    };
    const limit: std.Io.Limit = .limited(4096);
    const text = try tmp.dir.readFileAlloc(testing.io, "before.txt", testing.allocator, limit);
    defer testing.allocator.free(text);
    try testing.expectEqual(@as(usize, 4), std.mem.count(u8, text, "\n"));
    try testing.expect(std.mem.startsWith(u8, text, "1 2048 "));
}
