// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The upstream extras of 02-base sec. 3 as read from `conf/upstream.zon` (UP-01 to UP-04):
//! for each archive its name, version, URL, SHA-256, archive file name, install path, the
//! edition that installs it, the leading directories it holds and its program (UP-05), and
//! the hosts an archive may come from.
//!
//! Every field is checked by allow-list before any tool uses it (STANDARD ZT-04): URLs are
//! HTTPS on a host the file lists, compared by exact name (no subdomain match); install
//! paths are directories under `/opt`; file names are plain names of a `.tar.gz` or `.tar.xz`
//! archive; a program is a plain name.

const std = @import("std");

/// The editions an archive is installed on (02-base sec. 3).
pub const Edition = enum {
    both,
    desktop,
};

pub const Archive = struct {
    name: []const u8,
    version: []const u8,
    /// The release directory, `https://<host>/...`; the download is `<url_dir>/<asset>`.
    url_dir: []const u8,
    /// The file name upstream gives the archive.
    asset: []const u8,
    sha256: []const u8,
    /// The archive's file name in the cache and the pool.
    file: []const u8,
    /// The link the versioned directory `<path>-<version>` stands behind, e.g. `/opt/starship`.
    path: []const u8,
    edition: Edition,
    /// Leading directories of the archive dropped on unpacking (UP-05).
    strip: u2,
    /// The program in the versioned directory that `/usr/local/bin/<program>` links to.
    program: []const u8,

    /// True when a system of `edition` installs `a`.
    pub fn wanted(a: Archive, edition: enum { server, desktop }) bool {
        return a.edition == .both or edition == .desktop;
    }
};

pub const Upstream = struct {
    hosts: []const []const u8,
    archives: []const Archive,
};

pub const Error = error{ BadHost, BadName, BadVersion, BadUrl, BadSha256, BadFile, BadPath };

/// Checks every field; the first bad field names the error.
pub fn validate(u: Upstream) Error!void {
    for (u.hosts) |h| if (!validHost(h)) return error.BadHost;
    for (u.archives) |a| {
        if (!plainName(a.name, false)) return error.BadName;
        if (!plainName(a.version, false) or !std.ascii.isDigit(a.version[0]))
            return error.BadVersion;
        const host = hostOf(a.url_dir) orelse return error.BadUrl;
        if (!listed(u.hosts, host) or std.mem.indexOf(u8, a.url_dir, "..") != null or
            std.mem.indexOfAny(u8, a.url_dir, " ?#%\\") != null) return error.BadUrl;
        if (!validSha256(a.sha256)) return error.BadSha256;
        for ([_][]const u8{ a.asset, a.file }) |f| {
            const tar = std.mem.endsWith(u8, f, ".tar.gz") or std.mem.endsWith(u8, f, ".tar.xz");
            if (!plainName(f, true) or !tar) return error.BadFile;
        }
        if (!plainName(a.program, false)) return error.BadName;
        if (!std.mem.startsWith(u8, a.path, "/opt/") or !plainName(a.path[5..], false))
            return error.BadPath;
    }
}

/// `[A-Za-z0-9._+-]`, not starting with `.` or `-`; dots allowed only with `dots`, and never
/// two in a row.
fn plainName(s: []const u8, dots: bool) bool {
    if (s.len == 0 or s.len > 128 or s[0] == '.' or s[0] == '-') return false;
    if (std.mem.indexOf(u8, s, "..") != null) return false;
    for (s) |c| {
        if (c == '.' and !dots and !std.ascii.isDigit(s[0])) return false;
        if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "._+-", c) == null)
            return false;
    }
    return true;
}

fn validHost(h: []const u8) bool {
    if (h.len == 0 or h.len > 253) return false;
    for (h) |c| if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and c != '.' and c != '-')
        return false;
    return true;
}

fn listed(hosts: []const []const u8, host: []const u8) bool {
    for (hosts) |h| if (std.mem.eql(u8, h, host)) return true;
    return false;
}

fn validSha256(s: []const u8) bool {
    if (s.len != 64) return false;
    for (s) |c| if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return false;
    return true;
}

/// The host of an `https://` URL, or null for any other URL.
pub fn hostOf(link: []const u8) ?[]const u8 {
    const scheme = "https://";
    if (!std.mem.startsWith(u8, link, scheme)) return null;
    const rest = link[scheme.len..];
    const host = rest[0 .. std.mem.indexOfScalar(u8, rest, '/') orelse rest.len];
    if (host.len == 0 or std.mem.indexOfAny(u8, host, ":@") != null) return null;
    return host;
}

/// The download URL of `a`, allocated in `arena`.
pub fn url(arena: std.mem.Allocator, a: Archive) ![]const u8 {
    return std.fmt.allocPrint(arena, "{s}/{s}", .{ a.url_dir, a.asset });
}

/// The named archive, or null.
pub fn find(u: Upstream, name: []const u8) ?Archive {
    for (u.archives) |a| if (std.mem.eql(u8, a.name, name)) return a;
    return null;
}

/// Parses and validates ZON text. Results are allocated in `arena`; `gpa` is scratch.
pub fn parse(gpa: std.mem.Allocator, arena: std.mem.Allocator, source: [:0]const u8) !Upstream {
    var diagnostics: std.zon.parse.Diagnostics = undefined;
    const u = try std.zon.parse.fromSlice(Upstream, .{
        .gpa = gpa,
        .arena = arena,
        .source = source,
        .diagnostics = &diagnostics,
    });
    try validate(u);
    return u;
}

const testing = std.testing;

const starship: Archive = .{
    .name = "starship",
    .version = "1.27.0",
    .url_dir = "https://github.com/starship/starship/releases/download/v1.27.0",
    .asset = "starship-x86_64-unknown-linux-musl.tar.gz",
    .sha256 = "10c8eb4cb3b761d9bf59ea828444c2dab36c900b7d69a69e08814b286969df89",
    .file = "starship-1.27.0-x86_64-unknown-linux-musl.tar.gz",
    .path = "/opt/starship",
    .edition = .both,
    .strip = 0,
    .program = "starship",
};

const good: Upstream = .{ .hosts = &.{"github.com"}, .archives = &.{starship} };

test "validate accepts the pins of conf/upstream.zon: a .tar.xz, a directory to strip" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const u = try parse(testing.allocator, a.allocator(), @embedFile("conf_upstream"));
    const zig = find(u, "zig").?;
    try testing.expectEqualStrings("0.17.0", zig.version);
    try testing.expectEqual(@as(u2, 1), zig.strip);
    try testing.expectEqual(Edition.desktop, find(u, "lite-xl").?.edition);
    try testing.expect(find(u, "lite-xl").?.wanted(.desktop));
    try testing.expect(!find(u, "lite-xl").?.wanted(.server));
    try testing.expect(zig.wanted(.server));
}

/// The pinned archive with one field changed, built at compile time so the slice it returns
/// points at static data.
fn with(comptime field: []const u8, comptime value: []const u8) Upstream {
    const a = comptime blk: {
        var x = starship;
        @field(x, field) = value;
        break :blk x;
    };
    return .{ .hosts = good.hosts, .archives = &.{a} };
}

test "validate accepts the pinned Starship" {
    try validate(good);
    try testing.expectEqualStrings("1.27.0", find(good, "starship").?.version);
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    try testing.expectEqualStrings(
        "https://github.com/starship/starship/releases/download/v1.27.0/" ++
            "starship-x86_64-unknown-linux-musl.tar.gz",
        try url(a.allocator(), starship),
    );
    try testing.expect(find(good, "zig") == null);
}

test "hostOf: HTTPS only, the host without port or path" {
    try testing.expectEqualStrings("github.com", hostOf("https://github.com/a/b").?);
    try testing.expect(hostOf("http://github.com/a") == null);
    try testing.expect(hostOf("https://") == null);
    try testing.expect(hostOf("https://github.com:8443/a") == null);
    try testing.expect(hostOf("https://user@github.com/a") == null);
}

test "validate refuses each bad field" {
    try testing.expectError(error.BadUrl, validate(with("url_dir", "http://github.com/x")));
    try testing.expectError(error.BadUrl, validate(with("url_dir", "https://evil.github.com/x")));
    const lookalike = "https://github.com.evil.net/x";
    try testing.expectError(error.BadUrl, validate(with("url_dir", lookalike)));
    try testing.expectError(error.BadUrl, validate(with("url_dir", "https://github.com/a/../b")));
    try testing.expectError(error.BadFile, validate(with("asset", "x/../y.tar.gz")));
    try testing.expectError(error.BadName, validate(with("name", "Star;ship")));
    try testing.expectError(error.BadVersion, validate(with("version", "1.27 0")));
    try testing.expectError(error.BadSha256, validate(with("sha256", "B7C2")));
    try testing.expectError(error.BadFile, validate(with("file", "../starship.tar.gz")));
    try testing.expectError(error.BadFile, validate(with("file", "starship.zip")));
    try testing.expectError(error.BadName, validate(with("program", "../bin/sh")));
    try testing.expectError(error.BadName, validate(with("program", "star ship")));
    try testing.expectError(error.BadPath, validate(with("path", "/usr/local/starship")));
    try testing.expectError(error.BadPath, validate(with("path", "/opt/../etc")));
    const no_host: Upstream = .{ .hosts = &.{"git hub"}, .archives = &.{} };
    try testing.expectError(error.BadHost, validate(no_host));
}
