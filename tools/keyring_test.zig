// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `keyring.zig` (08-pipeline RP-02, RP-04), kept apart so each file stays
//! within STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const keyring = @import("keyring.zig");

const testing = std.testing;

test "the zethro source: one deb822 stanza, the address, the suite, signed by the keyring" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try keyring.sources(&out.writer, "https://repo.zethro.invalid/");
    const want =
        \\Types: deb
        \\URIs: https://repo.zethro.invalid/
        \\Suites: zethro
        \\Components: main
        \\Signed-By: /usr/share/keyrings/zethro-archive-keyring.pgp
        \\
    ;
    try testing.expect(std.mem.startsWith(u8, out.written(), "# "));
    try testing.expect(std.mem.endsWith(u8, out.written(), want));
    // No option that would let apt skip the signature (R-SEC-08).
    try testing.expect(std.mem.indexOf(u8, out.written(), "rusted") == null);
}

test "the paths of the keyring package and the test images' address (09-testing MX-09)" {
    const key = "usr/share/keyrings/zethro-archive-keyring.pgp";
    try testing.expectEqualStrings(key, keyring.key_path);
    try testing.expectEqualStrings("etc/apt/sources.list.d/zethro.sources", keyring.sources_path);
    try testing.expectEqualStrings("http://10.0.2.100/", keyring.test_url);
    try testing.expect(keyring.validUrl(keyring.test_url));
}

test "validUrl: http or https, a host and a path of safe characters, a closing slash" {
    for ([_][]const u8{
        "https://repo.zethro.invalid/",
        "https://repo.example.org/debian/",
        "http://10.0.2.100/",
    }) |u| try testing.expect(keyring.validUrl(u));
    for ([_][]const u8{
        "",
        "https://repo.zethro.invalid",
        "ftp://repo.zethro.invalid/",
        "https:///",
        "https://repo zethro/",
        "https://repo.zethro.invalid/\nSigned-By: /x/",
        "https://repo.zethro.invalid/#/",
        "https://user@repo.zethro.invalid/",
        "HTTPS://repo.zethro.invalid/",
    }) |u| try testing.expect(!keyring.validUrl(u));
}

test "validUrl: a port on the loopback alone, for the rehearsal (08-pipeline RL-09)" {
    try testing.expect(keyring.validUrl("http://127.0.0.1:8411/"));
    try testing.expect(!keyring.validUrl("http://127.0.0.1:/"));
    try testing.expect(!keyring.validUrl("http://127.0.0.1:84a/"));
    try testing.expect(!keyring.validUrl("http://127.0.0.1:123456/"));
    try testing.expect(!keyring.validUrl("https://repo.zethro.example:8443/"));
    try testing.expect(!keyring.validUrl("http://10.0.2.100:80/"));
}
