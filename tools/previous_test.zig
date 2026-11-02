// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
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
    const got = try previous.debs(a.allocator(), "0.7.0", "1.0.1", &pkg, &test_pkg);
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
    const zig = "/opt/zig/zig";
    const argv = try previous.buildArgv(a.allocator(), zig, "v0.7.0", "/c/previous", key, null);
    const want = [_][]const u8{
        "/opt/zig/zig", "build",               "image",
        "-Dtest=true",  "-Dcache=/c/previous", "-Dsigning-key=/c/previous/release-key",
    };
    try testing.expectEqual(want.len, argv.len);
    for (want, argv) |w, g| try testing.expectEqualStrings(w, g);
}

test "the Debian packages this tree's lock adds over the previous one's, by file (MX-12)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const old =
        \\# header
        \\
        \\Package: curl
        \\Version: 8.14.1-2
        \\Filename: pool/main/c/curl/curl_8.14.1-2_amd64.deb
        \\Size: 1
        \\SHA256: 00
        \\
    ;
    const new = old ++
        \\
        \\Package: bpftool
        \\Version: 7.5.0+6.12.107-1
        \\Filename: pool/main/l/linux/bpftool_7.5.0+6.12.107-1_amd64.deb
        \\Size: 1
        \\SHA256: 00
        \\
    ;
    const added = try previous.newDebs(a.allocator(), new, old);
    try testing.expectEqual(@as(usize, 1), added.len);
    try testing.expectEqualStrings("bpftool_7.5.0+6.12.107-1_amd64.deb", added[0]);
    try testing.expectEqual(@as(usize, 0), (try previous.newDebs(a.allocator(), old, old)).len);
    // A file name outside the allow-list of a pool name is refused.
    const bad = old ++ "\nFilename: pool/main/x/x/../../etc_1_all.deb\n";
    try testing.expectError(error.BadLock, previous.newDebs(a.allocator(), bad, old));
}

test "debs: none of the release's own when the tree has its version (D10.15)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const pkg = [_][]const u8{ "zethro-setup_1.0.1_amd64.deb", "zethro-theme_1.0.1_all.deb" };
    const test_pkg = [_][]const u8{"zethro-keyring_1.0.1_all.deb"};
    const same = try previous.debs(a.allocator(), "1.0.1", "1.0.1", &pkg, &test_pkg);
    try testing.expectEqual(@as(usize, 0), same.len);
    const older = try previous.debs(a.allocator(), "1.0.1", "1.0.2", &pkg, &test_pkg);
    try testing.expectEqual(@as(usize, 3), older.len);
}

test "nextDebs: the tree's packages at the test version but its keyring (MX-12, D10.15)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const names = [_][]const u8{
        "zethro-setup_1.0.1+t1_amd64.deb", "zethro-keyring_1.0.1+t1_all.deb",
        "zethro-doc_1.0.1+t1_all.deb",     "zethro-doc_1.0.1_all.deb",
        "zethro-doctor",
    };
    const got = try previous.nextDebs(a.allocator(), "1.0.1", &names);
    try testing.expectEqual(@as(usize, 2), got.len);
    try testing.expectEqualStrings("zethro-setup_1.0.1+t1_amd64.deb", got[0]);
    try testing.expectEqualStrings("zethro-doc_1.0.1+t1_all.deb", got[1]);
}

test "the build of v1.0.1 takes the published public key, and fails without it (D10.15)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const key = "/c/previous/release-key";
    const zig = "/opt/zig/zig";
    const argv = try previous.buildArgv(a.allocator(), zig, "v1.0.1", "/c/previous", key, "/k.asc");
    try testing.expectEqual(@as(usize, 6), argv.len);
    try testing.expectEqualStrings("-Drelease-key=/k.asc", argv[5]);
    const none = previous.buildArgv(a.allocator(), zig, "v1.0.1", "/c/previous", key, null);
    try testing.expectError(error.NoReleaseKey, none);
}

test "hasVariants: the test images carry their variant from 0.8 (MX-13, D10.15)" {
    try testing.expect(!previous.hasVariants("v0.7.0"));
    try testing.expect(previous.hasVariants("v0.8.0"));
    try testing.expect(previous.hasVariants("v1.0.1"));
    try testing.expect(previous.hasVariants("v10.0.0"));
}
