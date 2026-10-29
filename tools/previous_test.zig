// SPDX-License-Identifier: BSD-2-Clause
//! Unit tests of `previous.zig` (09-testing MX-12), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const previous = @import("previous.zig");

const testing = std.testing;

test "validTag: v and three numbers, nothing else" {
    try testing.expect(previous.validTag("v0.7.0"));
    try testing.expect(previous.validTag("v10.0.12"));
    for ([_][]const u8{ "", "0.7.0", "v0.7", "v0.7.0-rc1", "v0.7.0;rm", "v.7.0", "main" }) |t|
        try testing.expect(!previous.validTag(t));
}

test "versionOf: the manifest version of the tag, v dropped" {
    try testing.expectEqualStrings("0.7.0", previous.versionOf("v0.7.0"));
}

test "debs: the release's packages of zig-out/pkg but its keyring, and the test keyring" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const pkg = [_][]const u8{
        "zethro-setup_0.7.0_amd64.deb",  "zethro-keyring_0.7.0_all.deb",
        "zethro-theme_0.7.0_all.deb",    "zethro-setup_0.6.0_amd64.deb",
        "zethro-update_0.7.0_amd64.deb", "zethro-doctor",
    };
    const test_pkg = [_][]const u8{
        "zethro-keyring_0.7.0_all.deb",
        "zethro-keyring_0.6.0_all.deb",
    };
    const got = try previous.debs(a.allocator(), "0.7.0", &pkg, &test_pkg);
    const want = [_][]const u8{
        "pkg/zethro-setup_0.7.0_amd64.deb",  "pkg/zethro-theme_0.7.0_all.deb",
        "pkg/zethro-update_0.7.0_amd64.deb", "test-pkg/zethro-keyring_0.7.0_all.deb",
    };
    try testing.expectEqual(want.len, got.len);
    for (want, got) |w, g| try testing.expectEqualStrings(w, g);
}

test "the build of the tag: its own image step, test images, its cache, a key of its own" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const key = "/c/previous/release-key";
    const argv = try previous.buildArgv(a.allocator(), "/opt/zig/zig", "/c/previous", key);
    const want = [_][]const u8{
        "/opt/zig/zig", "build",               "image",
        "-Dtest=true",  "-Dcache=/c/previous", "-Dsigning-key=/c/previous/release-key",
    };
    try testing.expectEqual(want.len, argv.len);
    for (want, argv) |w, g| try testing.expectEqualStrings(w, g);
}
