// SPDX-License-Identifier: BSD-2-Clause
//! The pinned base of 02-base sec. 1 as read from `conf/base.zon` (PB-01).
//!
//! Every field is checked by allow-list before any tool uses it (HACKING ZT-04): the suite
//! is Debian 13's, the components are Debian's four, mirrors are HTTPS on the two Debian
//! hosts the chapter names, and the snapshot is a snapshot.debian.org timestamp.

const std = @import("std");

pub const Base = struct {
    suite: []const u8,
    release: []const u8,
    components: []const []const u8,
    mirror: []const u8,
    snapshot_mirror: []const u8,
    snapshot: []const u8,
};

pub const Error = error{ BadSuite, BadRelease, BadComponent, BadMirror, BadSnapshot };

/// Checks every field of `b`; the first bad field names the error.
pub fn validate(b: Base) Error!void {
    _ = b;
    return error.BadSuite;
}

/// Parses and validates ZON text. Results are allocated in `arena`; `gpa` is scratch.
/// Unknown fields are refused.
pub fn parse(gpa: std.mem.Allocator, arena: std.mem.Allocator, source: [:0]const u8) !Base {
    _ = gpa;
    _ = arena;
    _ = source;
    return error.BadSuite;
}

const testing = std.testing;

const good: Base = .{
    .suite = "trixie",
    .release = "13.7",
    .components = &.{ "main", "contrib", "non-free", "non-free-firmware" },
    .mirror = "https://deb.debian.org/debian",
    .snapshot_mirror = "https://snapshot.debian.org/archive/debian",
    .snapshot = "20260913T000000Z",
};

test "validate accepts the pinned base" {
    try validate(good);
}

test "validate refuses each bad field" {
    var b = good;
    b.suite = "sid";
    try testing.expectError(error.BadSuite, validate(b));
    b = good;
    for ([_][]const u8{ "13", "12.4", "13.x", "13.7.0", "13.", "13.1000" }) |r| {
        b.release = r;
        try testing.expectError(error.BadRelease, validate(b));
    }
    b = good;
    b.components = &.{ "main", "updates" };
    try testing.expectError(error.BadComponent, validate(b));
    b = good;
    b.components = &.{};
    try testing.expectError(error.BadComponent, validate(b));
    b = good;
    for ([_][]const u8{
        "http://deb.debian.org/debian",
        "https://deb.debian.org.evil.example/debian",
        "https://mirror.example/debian",
    }) |m| {
        b.mirror = m;
        try testing.expectError(error.BadMirror, validate(b));
    }
    b = good;
    b.snapshot_mirror = "https://deb.debian.org/debian";
    try testing.expectError(error.BadMirror, validate(b));
    b = good;
    for ([_][]const u8{ "", "20260913", "20260913T000000", "2026091XT000000Z", "20261313T000000Z" }) |s| {
        b.snapshot = s;
        try testing.expectError(error.BadSnapshot, validate(b));
    }
}

test "parse reads ZON and refuses unknown fields" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const b = try parse(testing.allocator, arena.allocator(),
        \\.{
        \\    .suite = "trixie",
        \\    .release = "13.7",
        \\    .components = .{ "main", "contrib", "non-free", "non-free-firmware" },
        \\    .mirror = "https://deb.debian.org/debian",
        \\    .snapshot_mirror = "https://snapshot.debian.org/archive/debian",
        \\    .snapshot = "20260913T000000Z",
        \\}
    );
    try testing.expectEqualStrings("13.7", b.release);
    try testing.expectError(error.ParseZon, parse(testing.allocator, arena.allocator(),
        \\.{ .suite = "trixie", .extra = 1 }
    ));
}
