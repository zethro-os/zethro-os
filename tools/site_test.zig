// SPDX-License-Identifier: BSD-2-Clause
//! Unit tests of `site.zig` (08-pipeline sec. 5), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const site = @import("site.zig");

const testing = std.testing;

test "tags: v-tags newest first with date and subject; others left out (WS-08)" {
    const text = "v0.6.0 2026-10-24 Release 0.6\nv0.7.0 2026-10-29 Release 0.7\n" ++
        "nightly 2026-10-01 x\n";
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const tags = try site.tags(a.allocator(), text);
    try testing.expectEqual(@as(usize, 2), tags.len);
    try testing.expectEqualStrings("v0.7.0", tags[0].name);
    try testing.expectEqualStrings("2026-10-29", tags[0].date);
    try testing.expectEqualStrings("Release 0.7", tags[0].subject);
}

test "sums: the checksum of each image of SHA256SUMS, by name (WS-02)" {
    const text = "0000000000000000000000000000000000000000000000000000000000000001" ++
        "  zethro-os-0.9-server-amd64.iso\ngarbage\n";
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const s = try site.sums(a.allocator(), text);
    try testing.expectEqual(@as(usize, 1), s.len);
    try testing.expectEqualStrings("zethro-os-0.9-server-amd64.iso", s[0].name);
    try testing.expectEqual(@as(u8, '1'), s[0].hex[63]);
}

test "hostOf: the host of the repository's address (RP-04)" {
    const host = site.hostOf("https://repo.zethro.invalid/").?;
    try testing.expectEqualStrings("repo.zethro.invalid", host);
    try testing.expectEqual(@as(?[]const u8, null), site.hostOf("http://x/"));
}

test "run: the whole site from the repository, every page checked (WS-01, WS-06)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const out = "zig-out/test-site";
    const n = try site.run(testing.allocator, arena.allocator(), testing.io, .{
        .root = ".",
        .out = out,
        .version = "0.9",
        .repo_url = "https://repo.zethro.invalid/",
        .sums = null,
        .tags = "v0.7.0 2026-10-29 Release 0.7\n",
    });
    try testing.expect(n >= 7);
    var dir = try std.Io.Dir.cwd().openDir(testing.io, out, .{});
    defer dir.close(testing.io);
    const want = [_][]const u8{
        "index.html",   "download.html",  "install.html", "user.html",       "admin.html",
        "screens.html", "changelog.html", "site.css",     "zethro-mark.svg",
    };
    for (want) |f| _ = try dir.statFile(testing.io, f, .{});
    try std.Io.Dir.cwd().deleteTree(testing.io, out);
}
