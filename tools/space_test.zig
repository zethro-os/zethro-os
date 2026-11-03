// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Tests of the free space of a unit (03-installer IN-18): the largest gap between the
//! partitions of a unit, where the custom partitioning entries propose, and the 20 GiB below
//! which they refuse.

const std = @import("std");
const space = @import("space.zig");

const testing = std.testing;
const mib: u64 = 2048; // sectors of 512 bytes
const gib: u64 = 1024 * mib;

test "IN-18: the layout of H-31: the gap between the NTFS partition and the second recovery" {
    // Recovery 1 GiB, ESP 260 MiB, NTFS 200 GiB, a gap of 29 GiB, recovery 1 GiB at the end.
    const total = 232 * gib;
    const r2 = total - 1 * gib - 33;
    const parts = [_]space.Part{
        .{ .start = 1 * mib, .sectors = 1 * gib },
        .{ .start = 1 * mib + 1 * gib, .sectors = 260 * mib },
        .{ .start = 1 * mib + 1 * gib + 260 * mib, .sectors = 200 * gib },
        .{ .start = r2 - r2 % mib, .sectors = 1 * gib },
    };
    const gap = space.largestGap(total, &parts);
    try testing.expectEqual(@as(u64, 1 * mib + 1 * gib + 260 * mib + 200 * gib), gap.start);
    try testing.expect(gap.sectors >= 29 * gib - 2 * mib and gap.sectors <= 31 * gib);
    try testing.expect(space.enough(gap));
}

test "IN-18: an empty unit is one gap, aligned to 1 MiB" {
    const gap = space.largestGap(64 * gib, &.{});
    try testing.expectEqual(1 * mib, gap.start);
    try testing.expect(gap.start % mib == 0 and gap.sectors % mib == 0);
    try testing.expect(gap.sectors >= 64 * gib - 2 * mib);
}

test "IN-18: a full unit has no gap; the largest of two gaps wins; slivers are not gaps" {
    const full = [_]space.Part{.{ .start = 1 * mib, .sectors = 64 * gib - 2 * mib }};
    try testing.expectEqual(@as(u64, 0), space.largestGap(64 * gib, &full).sectors);
    // The parts need not be sorted.
    const two = [_]space.Part{
        .{ .start = 40 * gib, .sectors = 4 * gib },
        .{ .start = 1 * mib, .sectors = 10 * gib },
    };
    const gap = space.largestGap(64 * gib, &two);
    try testing.expectEqual(@as(u64, 10 * gib + 1 * mib), gap.start);
    // A partition 100 sectors past the first MiB: the sliver before it is no gap, and the
    // gap after it is aligned up.
    const sliver = [_]space.Part{.{ .start = 1 * mib + 100, .sectors = 63 * gib }};
    const tail = space.largestGap(64 * gib, &sliver);
    try testing.expect(tail.start % mib == 0 and tail.sectors < 1 * gib);
}

test "IN-18: 20 GiB is the least; one sector under refuses" {
    try testing.expect(space.enough(.{ .start = 1 * mib, .sectors = 20 * gib }));
    try testing.expect(!space.enough(.{ .start = 1 * mib, .sectors = 20 * gib - 1 }));
    try testing.expect(!space.enough(.{ .start = 1 * mib, .sectors = 0 }));
}

test "IN-18: the sentence of the refusal names the size found and the size needed" {
    var buf: [256]u8 = undefined;
    const s = space.refusal(&buf, 12 * gib * 512);
    try testing.expect(std.mem.indexOf(u8, s, "20 GB") != null);
    try testing.expect(std.mem.indexOf(u8, s, "12.") != null);
}
