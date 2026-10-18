// SPDX-License-Identifier: BSD-2-Clause
//! The upstream extras of 02-base sec. 3 as read from `conf/upstream.zon` (UP-01 to UP-04):
//! for each archive its name, version, URL, SHA-256, archive file name and install path,
//! and the hosts an archive may come from.
//!
//! Every field is checked by allow-list before any tool uses it (STANDARD ZT-04): URLs are
//! HTTPS on a host the file lists, compared by exact name (no subdomain match); install
//! paths are directories under `/opt`; file names are plain names of a `.tar.gz` archive.

const std = @import("std");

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
};

pub const Upstream = struct {
    hosts: []const []const u8,
    archives: []const Archive,
};

pub const Error = error{ BadHost, BadName, BadVersion, BadUrl, BadSha256, BadFile, BadPath };

/// Checks every field; the first bad field names the error.
pub fn validate(u: Upstream) Error!void {
    _ = u;
    return error.BadHost;
}

/// The host of an `https://` URL, or null for any other URL.
pub fn hostOf(link: []const u8) ?[]const u8 {
    _ = link;
    return null;
}

/// The download URL of `a`, allocated in `arena`.
pub fn url(arena: std.mem.Allocator, a: Archive) ![]const u8 {
    _ = arena;
    _ = a;
    return error.NotImplemented;
}

/// The named archive, or null.
pub fn find(u: Upstream, name: []const u8) ?Archive {
    _ = u;
    _ = name;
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
    .version = "1.26.0",
    .url_dir = "https://github.com/starship/starship/releases/download/v1.26.0",
    .asset = "starship-x86_64-unknown-linux-musl.tar.gz",
    .sha256 = "b7c232b0e8249d8e55a40beb79c5c43a7d370f3f9408bd215deb0170daeaadf3",
    .file = "starship-1.26.0-x86_64-unknown-linux-musl.tar.gz",
    .path = "/opt/starship",
};

const good: Upstream = .{ .hosts = &.{"github.com"}, .archives = &.{starship} };

fn with(comptime field: []const u8, value: []const u8) Upstream {
    var a = starship;
    @field(a, field) = value;
    return .{ .hosts = good.hosts, .archives = &.{a} };
}

test "validate accepts the pinned Starship" {
    try validate(good);
    try testing.expectEqualStrings("1.26.0", find(good, "starship").?.version);
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    try testing.expectEqualStrings(
        "https://github.com/starship/starship/releases/download/v1.26.0/" ++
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
    try testing.expectError(error.BadVersion, validate(with("version", "1.26 0")));
    try testing.expectError(error.BadSha256, validate(with("sha256", "B7C2")));
    try testing.expectError(error.BadFile, validate(with("file", "../starship.tar.gz")));
    try testing.expectError(error.BadFile, validate(with("file", "starship.zip")));
    try testing.expectError(error.BadPath, validate(with("path", "/usr/local/starship")));
    try testing.expectError(error.BadPath, validate(with("path", "/opt/../etc")));
    const no_host: Upstream = .{ .hosts = &.{"git hub"}, .archives = &.{} };
    try testing.expectError(error.BadHost, validate(no_host));
}
