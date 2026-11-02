// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of the upgrade cell (09-testing MX-12, MX-19): its expectation file keeps the
//! owner's files, and its doctor result is the fresh install's, not the previous release's.

const std = @import("std");
const expect = @import("expect.zig");
const include = @import("expect_include.zig");

const testing = std.testing;

const upgrade_cell = "uefi-server-2g-encrypted-dhcp-previous";
const fresh_cell = "uefi-server-2g-encrypted-dhcp-fresh";

/// The cell's file with its parts in place.
fn expanded(name: []const u8) ![]u8 {
    var dir = try std.Io.Dir.cwd().openDir(testing.io, "tests/matrix", .{});
    defer dir.close(testing.io);
    const file = try std.fmt.allocPrint(testing.allocator, "{s}.expect", .{name});
    defer testing.allocator.free(file);
    const limit: std.Io.Limit = .limited(expect.max_file_bytes);
    const text = try dir.readFileAlloc(testing.io, file, testing.allocator, limit);
    defer testing.allocator.free(text);
    return include.expand(testing.allocator, testing.io, dir, text);
}

/// The `expect` and `allow` lines of the doctor phase that starts at the `nth` line `ssh doctor`
/// (the last one for `nth` null), to the phase's next `ssh`, `forbid` or `reboot` line.
fn doctorLines(text: []const u8, nth: ?usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(testing.allocator);
    var seen: usize = 0;
    var total: usize = 0;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |l| if (std.mem.eql(u8, l, "ssh doctor")) {
        total += 1;
    };
    const want = nth orelse total - 1;
    var inside = false;
    it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |l| {
        if (std.mem.eql(u8, l, "ssh doctor")) {
            inside = seen == want;
            seen += 1;
            continue;
        }
        const stops = std.mem.startsWith(u8, l, "ssh ") or
            std.mem.startsWith(u8, l, "forbid ") or std.mem.startsWith(u8, l, "reboot");
        if (inside and stops) break;
        if (!inside) continue;
        if (std.mem.startsWith(u8, l, "expect ") or std.mem.startsWith(u8, l, "allow "))
            try out.print(testing.allocator, "{s}\n", .{l});
    }
    return out.toOwnedSlice(testing.allocator);
}

test "the upgraded system's expected doctor result is the fresh install's (MX-19)" {
    const fresh = try expanded(fresh_cell);
    defer testing.allocator.free(fresh);
    const upgraded = try expanded(upgrade_cell);
    defer testing.allocator.free(upgraded);
    const want = try doctorLines(fresh, 0);
    defer testing.allocator.free(want);
    const got = try doctorLines(upgraded, null);
    defer testing.allocator.free(got);
    try testing.expect(want.len > 200);
    try testing.expectEqualStrings(want, got);
    // The doctor after the update is the cell's last, and it follows the update.
    try testing.expect(std.mem.lastIndexOf(u8, upgraded, "ssh update\n").? <
        std.mem.lastIndexOf(u8, upgraded, "ssh doctor\n").?);
}

test "the upgrade cell saves the owner's files before the update and verifies them after (MX-19)" {
    const text = try expanded(upgrade_cell);
    defer testing.allocator.free(text);
    const save = std.mem.indexOf(u8, text, "ssh keepsave\n").?;
    const update = std.mem.indexOf(u8, text, "ssh update\n").?;
    const verify = std.mem.indexOf(u8, text, "ssh keepverify\n").?;
    try testing.expect(save < update and update < verify);
    try testing.expect(std.mem.indexOf(u8, text[verify..], "expect keep: ") != null);
    // The update is from the previous release to the tree at the test version (MX-12).
    const release = "expect zethro-update: release @VERSION@\n";
    try testing.expect(std.mem.indexOf(u8, text, release) != null);
    try testing.expect(std.mem.indexOf(u8, text, "expect release @VERSION@+t1\n") != null);
    // A failed check ends the cell (the built-in forbids stay).
    try testing.expect(std.mem.indexOf(u8, text, "forbid FAIL R-\n") != null);
}

test "the cells of the previous release are those of v1.0.1 (MX-12)" {
    const text = try std.Io.Dir.cwd().readFileAlloc(
        testing.io,
        "conf/matrix.zon",
        testing.allocator,
        .limited(4096),
    );
    defer testing.allocator.free(text);
    try testing.expect(std.mem.indexOf(u8, text, ".previous = \"v1.0.1\"") != null);
}
