// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The pinned base of 02-base sec. 1 as read from `conf/base.zon` (PB-01).
//!
//! Every field is checked by allow-list before any tool uses it (STANDARD ZT-04): the suite
//! is Debian 13's, the components are Debian's four, mirrors are HTTPS on the Debian hosts
//! the chapters name, the snapshot is a snapshot.debian.org timestamp, and the base image is
//! a plain file name with its SHA-256 (03-installer sec. 1).

const std = @import("std");

pub const Base = struct {
    suite: []const u8,
    release: []const u8,
    components: []const []const u8,
    mirror: []const u8,
    security_mirror: []const u8,
    snapshot_mirror: []const u8,
    snapshot: []const u8,
    image: Image,
};

/// The base image the installer image is built from (03-installer sec. 1): a file name, its
/// SHA-256 as lower-case hex, and the directory on Debian's CD host that holds it with its
/// signed `SHA256SUMS` (08-pipeline PB-05).
pub const Image = struct { name: []const u8, sha256: []const u8, url: []const u8 };

pub const Error = error{ BadSuite, BadRelease, BadComponent, BadMirror, BadSnapshot, BadImage };

/// Checks every field of `b`; the first bad field names the error.
pub fn validate(b: Base) Error!void {
    if (!std.mem.eql(u8, b.suite, "trixie")) return error.BadSuite;
    if (!std.mem.startsWith(u8, b.release, "13.")) return error.BadRelease;
    const minor = b.release[3..];
    if (minor.len == 0 or minor.len > 2 or !allDigits(minor)) return error.BadRelease;
    if (b.components.len == 0) return error.BadComponent;
    for (b.components) |c| {
        _ = std.meta.stringToEnum(Component, c) orelse return error.BadComponent;
    }
    if (!std.mem.startsWith(u8, b.mirror, "https://deb.debian.org/")) return error.BadMirror;
    if (!std.mem.startsWith(u8, b.snapshot_mirror, "https://snapshot.debian.org/"))
        return error.BadMirror;
    if (!std.mem.startsWith(u8, b.security_mirror, "https://security.debian.org/"))
        return error.BadMirror;
    if (!validSnapshot(b.snapshot)) return error.BadSnapshot;
    if (!validImageName(b.image.name) or !validSha256(b.image.sha256)) return error.BadImage;
    if (!validImageUrl(b.image.url)) return error.BadImage;
}

/// `https://cdimage.debian.org/` and a path of safe characters, without a closing slash.
fn validImageUrl(s: []const u8) bool {
    const host = "https://cdimage.debian.org/";
    if (!std.mem.startsWith(u8, s, host) or s.len == host.len or s[s.len - 1] == '/') return false;
    for (s[host.len..]) |c| {
        if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "._+-/", c) == null)
            return false;
    }
    return std.mem.indexOf(u8, s, "..") == null;
}

/// `[A-Za-z0-9._+-]+\.iso`, not starting with `-` or `.`: a plain file name, no path.
fn validImageName(s: []const u8) bool {
    if (s.len < 5 or s.len > 128 or !std.mem.endsWith(u8, s, ".iso")) return false;
    if (s[0] == '-' or s[0] == '.') return false;
    for (s) |c| {
        if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "._+-", c) == null)
            return false;
    }
    return true;
}

fn validSha256(s: []const u8) bool {
    if (s.len != 64) return false;
    for (s) |c| if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return false;
    return true;
}

const Component = enum { main, contrib, @"non-free", @"non-free-firmware" };

fn allDigits(s: []const u8) bool {
    for (s) |c| if (!std.ascii.isDigit(c)) return false;
    return true;
}

/// `YYYYMMDDTHHMMSSZ`, the timestamp form of snapshot.debian.org.
fn validSnapshot(s: []const u8) bool {
    if (s.len != 16 or s[8] != 'T' or s[15] != 'Z') return false;
    if (!allDigits(s[0..8]) or !allDigits(s[9..15])) return false;
    const field = struct {
        fn at(t: []const u8, i: usize) u8 {
            return (t[i] - '0') * 10 + (t[i + 1] - '0');
        }
    }.at;
    const month, const day = .{ field(s, 4), field(s, 6) };
    const hour, const minute, const second = .{ field(s, 9), field(s, 11), field(s, 13) };
    return month >= 1 and month <= 12 and day >= 1 and day <= 31 and
        hour < 24 and minute < 60 and second < 60;
}

/// Parses and validates ZON text. Results are allocated in `arena`; `gpa` is scratch.
/// Unknown fields are refused.
pub fn parse(gpa: std.mem.Allocator, arena: std.mem.Allocator, source: [:0]const u8) !Base {
    var diagnostics: std.zon.parse.Diagnostics = undefined;
    const b = try std.zon.parse.fromSlice(Base, .{
        .gpa = gpa,
        .arena = arena,
        .source = source,
        .diagnostics = &diagnostics,
    });
    try validate(b);
    return b;
}

const testing = std.testing;

const good: Base = .{
    .suite = "trixie",
    .release = "13.7",
    .components = &.{ "main", "contrib", "non-free", "non-free-firmware" },
    .mirror = "https://deb.debian.org/debian",
    .security_mirror = "https://security.debian.org/debian-security",
    .snapshot_mirror = "https://snapshot.debian.org/archive/debian",
    .snapshot = "20260913T000000Z",
    .image = .{
        .name = "debian-13.7.0-amd64-netinst.iso",
        .sha256 = "a7ef94ac2fb9a7fec454552abd629b7cc9d5155c886165a45649f5ce6167e355",
        .url = "https://cdimage.debian.org/debian-cd/13.7.0/amd64/iso-cd",
    },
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
    b.security_mirror = "http://security.debian.org/debian-security";
    try testing.expectError(error.BadMirror, validate(b));
    b = good;
    for ([_][]const u8{ "", "../x.iso", "a b.iso", "debian.img", "-x.iso" }) |n| {
        b.image.name = n;
        try testing.expectError(error.BadImage, validate(b));
    }
    // 08-pipeline PB-05: the directory of the image and its signed sums, on Debian's CD host.
    b = good;
    for ([_][]const u8{
        "http://cdimage.debian.org/debian-cd/13.7.0/amd64/iso-cd",
        "https://cdimage.debian.org.evil.example/debian-cd/13.7.0/amd64/iso-cd",
        "https://saimei.ftp.acc.umu.se/debian-cd/13.7.0/amd64/iso-cd",
        "https://cdimage.debian.org/debian-cd/13.7.0/amd64/iso-cd/",
        "https://cdimage.debian.org/debian-cd/13.7.0/amd64/iso cd",
    }) |u| {
        b.image.url = u;
        try testing.expectError(error.BadImage, validate(b));
    }
    b = good;
    const upper = "C998FE73CA8DBCE235F189A2A92873BF0A8F70B0982F361629A18A0F38B6FE92";
    for ([_][]const u8{ "", "c998", upper }) |h| {
        b.image.sha256 = h;
        try testing.expectError(error.BadImage, validate(b));
    }
    b = good;
    const bad_snapshots = [_][]const u8{
        "", "20260913", "20260913T000000", "2026091XT000000Z", "20261313T000000Z",
    };
    for (bad_snapshots) |s| {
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
        \\    .security_mirror = "https://security.debian.org/debian-security",
        \\    .snapshot_mirror = "https://snapshot.debian.org/archive/debian",
        \\    .snapshot = "20260913T000000Z",
        \\    .image = .{
        \\        .name = "debian-13.7.0-amd64-netinst.iso",
        \\        .sha256 = "a7ef94ac2fb9a7fec454552abd629b7cc9d5155c886165a45649f5ce6167e355",
        \\        .url = "https://cdimage.debian.org/debian-cd/13.7.0/amd64/iso-cd",
        \\    },
        \\}
    );
    try testing.expectEqualStrings("13.7", b.release);
    try testing.expectError(error.ParseZon, parse(testing.allocator, arena.allocator(),
        \\.{ .suite = "trixie", .extra = 1 }
    ));
}
