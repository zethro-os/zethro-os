// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `fetch_base.zig` (08-pipeline PB-05), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const fetch = @import("fetch_base.zig");

const testing = std.testing;

const name = "debian-13.7.0-amd64-netinst.iso";
const digest = "a7ef94ac2fb9a7fec454552abd629b7cc9d5155c886165a45649f5ce6167e355";
const edu = "d33ed0c64bde5ff43445c0c530f9da599954d8585771c55345cb840d7997d4a7";
const sums = digest ++ "  " ++ name ++ "\n" ++ edu ++ "  debian-edu-13.7.0-amd64-netinst.iso\n";

test "sumsHex: the digest of the image's own line of the signed SHA256SUMS" {
    try testing.expectEqualStrings(digest, fetch.sumsHex(sums, name).?);
    try testing.expect(fetch.sumsHex(sums, "13.7.0-amd64-netinst.iso") == null);
    try testing.expect(fetch.sumsHex(sums, "missing.iso") == null);
    try testing.expect(fetch.sumsHex("short  debian.iso\n", "debian.iso") == null);
}

test "the calls: gpgv on the role keys, curl over HTTPS only, redirects included" {
    const g = fetch.gpgvArgv("/d/SHA256SUMS.sign", "/d/SHA256SUMS");
    const want_g = [_][]const u8{
        "gpgv",               "--keyring",     "/usr/share/keyrings/debian-role-keys.gpg",
        "/d/SHA256SUMS.sign", "/d/SHA256SUMS",
    };
    try testing.expectEqualSlices([]const u8, &want_g, &g);
    const url = "https://cdimage.debian.org/x/a.iso";
    const c = fetch.curlArgv(url, "/d/a.iso.part");
    const want_c = [_][]const u8{
        "curl",      "-fsSL", "--proto",          "=https", "--proto-redir", "=https",
        "--tlsv1.2", "-w",    "%{url_effective}", "-o",     "/d/a.iso.part", url,
    };
    try testing.expectEqualSlices([]const u8, &want_c, &c);
}

test "goodSignature: gpgv's line for the CD signing key, not another key" {
    const by = "gpgv: Good signature from \"Debian CD signing key <debian-cd@lists.debian.org>\"\n";
    const ok = "gpgv: Signature made Sat 12 Sep 2026\n" ++
        "gpgv:                using RSA key DF9B9C49EAA9298432589D76DA87E80D6294BE9B\n" ++ by;
    try testing.expect(fetch.goodSignature(ok));
    const using = "gpgv:                using RSA key ";
    const other = using ++ "10460DAD76165AD81FBC0CE9988021A964E6EA7D\n" ++ by;
    try testing.expect(!fetch.goodSignature(other));
    try testing.expect(!fetch.goodSignature("gpgv: BAD signature from \"Debian CD\"\n"));
}

test "mirrorOk: HTTPS, and the same path below the host as on cdimage.debian.org" {
    const path = "/debian-cd/13.7.0/amd64/iso-cd/" ++ name;
    try testing.expect(fetch.mirrorOk("https://saimei.ftp.acc.umu.se" ++ path, path));
    try testing.expect(fetch.mirrorOk("https://cdimage.debian.org" ++ path, path));
    try testing.expect(!fetch.mirrorOk("http://saimei.ftp.acc.umu.se" ++ path, path));
    try testing.expect(!fetch.mirrorOk("https://saimei.ftp.acc.umu.se/other.iso", path));
    try testing.expect(!fetch.mirrorOk("https://a b" ++ path, path));
}

test "logLine: time, URL and mirror, size, digest, what it was checked against" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const sha: [32]u8 = @splat(0xab);
    const hex = "abababababababababababababababababababababababababababababababab";
    const url = "https://cdimage.debian.org/a.iso";
    try fetch.logLine(&out.writer, 1793222761, url, "https://m.example/a.iso", 7, sha, "sums");
    const want = "2026-10-28T21:26:01Z  " ++ url ++ " via https://m.example/a.iso  7  " ++
        hex ++ "  sums\n";
    try testing.expectEqualStrings(want, out.written());
    var same: Io.Writer.Allocating = .init(testing.allocator);
    defer same.deinit();
    try fetch.logLine(&same.writer, 0, "https://x/a", "https://x/a", 1, sha, "lock");
    try testing.expect(std.mem.indexOf(u8, same.written(), " via ") == null);
    const start = "1970-01-01T00:00:00Z  https://x/a  1  ";
    try testing.expect(std.mem.startsWith(u8, same.written(), start));
}
