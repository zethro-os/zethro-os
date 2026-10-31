// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `repo.zig` (08-pipeline PB-04, RP-05, RP-06), kept apart so each file
//! stays within STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const repo = @import("repo.zig");

const testing = std.testing;

test "poolPath: pool/main, the first letter, the package's name, the file" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const p = try repo.poolPath(a.allocator(), "zethro-setup_0.7.0_amd64.deb");
    try testing.expectEqualStrings("pool/main/z/zethro-setup/zethro-setup_0.7.0_amd64.deb", p);
    const bad = [_][]const u8{ "zethro-setup.deb", "_0.7_all.deb", "../x_1_all.deb", "a/b_1.deb" };
    for (bad) |n|
        try testing.expectError(error.BadValue, repo.poolPath(a.allocator(), n));
}

test "stanza: the control fields, then Filename, Size and SHA256, then a blank line" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    var sha: [32]u8 = undefined;
    for (&sha, 0..) |*b, i| b.* = @intCast(i);
    const control = "Package: zethro-keyring\nVersion: 0.7.0\nArchitecture: all\n\n";
    try repo.stanza(&out.writer, control, "pool/main/z/zethro-keyring/k.deb", 1234, sha);
    try testing.expectEqualStrings(
        "Package: zethro-keyring\nVersion: 0.7.0\nArchitecture: all\n" ++
            "Filename: pool/main/z/zethro-keyring/k.deb\nSize: 1234\n" ++
            "SHA256: 000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f\n\n",
        out.written(),
    );
}

test "date: RFC 2822 in UTC, as apt reads a Release file" {
    for ([_]struct { i64, []const u8 }{
        .{ 1792800000, "Sat, 24 Oct 2026 00:00:00 UTC" },
        .{ 0, "Thu, 01 Jan 1970 00:00:00 UTC" },
        .{ 951782400, "Tue, 29 Feb 2000 00:00:00 UTC" },
    }) |c| {
        var out: Io.Writer.Allocating = .init(testing.allocator);
        defer out.deinit();
        try repo.date(&out.writer, c[0]);
        try testing.expectEqualStrings(c[1], out.written());
    }
}

test "release: the fields of RP-05, Date from the commit date, the SHA-256 of each index" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    var sha: [32]u8 = @splat(0xab);
    _ = &sha;
    try repo.release(&out.writer, "0.7.0", 1792800000, &.{
        .{ .path = "main/binary-amd64/Packages", .size = 470, .sha256 = sha },
    });
    const want =
        \\Origin: Zethro OS
        \\Label: Zethro OS
        \\Suite: zethro
        \\Codename: zethro
        \\Version: 0.7.0
        \\Date: Sat, 24 Oct 2026 00:00:00 UTC
        \\Architectures: amd64 all
        \\Components: main
        \\Description: Zethro OS packages
        \\SHA256:
        \\
    ;
    const index = " abababababababababababababababababababababababababababababababab" ++
        " 470 main/binary-amd64/Packages\n";
    try testing.expectEqualStrings(want ++ index, out.written());
}

test "keyDir: an absolute, safe and short path, for gpg's agent socket beside it" {
    try repo.keyDir("/store/zethro/cache/test-signing-key");
    try testing.expectError(error.BadValue, repo.keyDir("relative/key"));
    try testing.expectError(error.BadValue, repo.keyDir("/store/zethro/../key"));
    try testing.expectError(error.BadValue, repo.keyDir("/store/zethro key"));
    // V, D07.1: gpg-agent refuses a socket name over the 107 bytes of a Unix socket's path;
    // its longest, `S.gpg-agent.browser`, then fits beside a directory of 87.
    const name: [86]u8 = @splat('a');
    const long = "/" ++ name;
    try repo.keyDir(long);
    try testing.expectError(error.BadValue, repo.keyDir(long ++ "a"));
}

test "the gpg calls: a test key without passphrase; the clear signature of Release" {
    const gen = repo.genKeyArgv("/c/test-signing-key");
    try testing.expectEqualStrings("gpg", gen[0]);
    try testing.expectEqualStrings("/c/test-signing-key", gen[2]);
    const tail = [_][]const u8{
        "--quick-gen-key", "Zethro OS test archive key", "ed25519", "sign", "never",
    };
    try testing.expectEqualSlices([]const u8, &tail, gen[gen.len - tail.len ..]);
    const sign = repo.signArgv("/c/k", "/r/dists/zethro/Release", "/r/dists/zethro/InRelease");
    const want = [_][]const u8{
        "gpg",                       "--homedir",               "/c/k",
        "--batch",                   "--yes",                   "--clearsign",
        "--digest-algo",             "SHA512",                  "-o",
        "/r/dists/zethro/InRelease", "/r/dists/zethro/Release",
    };
    try testing.expectEqualSlices([]const u8, &want, &sign);
}

test "aptArgv: apt-get update on a private state, the one source, no lock (RP-06)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const argv = try repo.aptArgv(a.allocator(), "/c/repo-check/good", "zethro");
    try testing.expectEqualStrings("apt-get", argv[0]);
    try testing.expectEqualStrings("update", argv[argv.len - 1]);
    const has = struct {
        fn f(v: []const []const u8, s: []const u8) bool {
            for (v) |x| if (std.mem.eql(u8, x, s)) return true;
            return false;
        }
    }.f;
    try testing.expect(has(argv, "Dir::Etc::SourceList=/c/repo-check/good/zethro.sources"));
    try testing.expect(has(argv, "Dir::Etc::SourceParts=-"));
    try testing.expect(has(argv, "Dir::State=/c/repo-check/good/state"));
    try testing.expect(has(argv, "Dir::State::status=/c/repo-check/good/status"));
    try testing.expect(has(argv, "Debug::NoLocking=1"));
    try testing.expect(has(argv, "APT::Sandbox::User=zethro"));
}

test "checkSource: a file: source of the repository signed by one keyring" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try repo.checkSource(&out.writer, "/w/zig-out/test-repo", "/c/repo-check/good/key.pgp");
    try testing.expectEqualStrings(
        "Types: deb\nURIs: file:/w/zig-out/test-repo\nSuites: zethro\nComponents: main\n" ++
            "Signed-By: /c/repo-check/good/key.pgp\n",
        out.written(),
    );
}
