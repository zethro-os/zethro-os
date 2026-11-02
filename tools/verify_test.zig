// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `verify.zig` (08-pipeline RL-08), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const verify = @import("verify.zig");

const testing = std.testing;

/// `pair` repeated 32 times: a SHA-256 in hex.
fn hex(comptime pair: *const [2]u8) *const [64]u8 {
    const text = comptime blk: {
        var out: [64]u8 = undefined;
        for (0..32) |i| @memcpy(out[2 * i ..][0..2], pair);
        break :blk out;
    };
    return &text;
}

test "addressOk: HTTPS as RP-04 checks it, or the rehearsal's loopback (RL-08, RL-09)" {
    try testing.expect(verify.addressOk("https://repo.zethro.example/"));
    try testing.expect(verify.addressOk("http://127.0.0.1:8411/"));
    const bad = [_][]const u8{
        "http://repo.zethro.example/", "http://127.0.0.1/",
        "http://127.0.0.1:84a/",       "http://127.0.0.1:841100/",
        "http://127.0.0.2:8411/",      "https://repo.zethro.example",
        "ftp://127.0.0.1:8411/",       "http://127.0.0.1:8411/x y/",
    };
    for (bad) |b| try testing.expect(!verify.addressOk(b));
}

test "curlArgv: HTTPS only for an HTTPS address, plain HTTP without redirects on loopback" {
    const s = verify.curlArgv("https://repo.zethro.example/images/1.0.0/SHA256SUMS", "out");
    try testing.expectEqualStrings("=https", s[3]);
    const l = verify.curlArgv("http://127.0.0.1:8411/images/1.0.0/SHA256SUMS", "out");
    try testing.expectEqualStrings("=http", l[3]);
    for (l) |a| try testing.expect(!std.mem.eql(u8, a, "-L") and !std.mem.eql(u8, a, "-fsSL"));
}

test "images: the two product images and the verifier of SHA256SUMS, names by allow-list" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const text = hex("aa") ++ "  zethro-os-1.0-desktop-amd64.iso\n" ++
        hex("bb") ++ "  zethro-os-1.0-server-amd64.iso\n" ++
        hex("cc") ++ "  zethro-verify-1.0.2-amd64\n";
    const got = try verify.images(a.allocator(), text, "1.0.2");
    try testing.expectEqual(@as(usize, 2), got.images.len);
    try testing.expectEqualStrings("zethro-os-1.0-server-amd64.iso", got.images[1].name);
    try testing.expectEqualStrings("zethro-verify-1.0.2-amd64", got.verifier.name);
    const two = hex("aa") ++ "  zethro-os-1.0-desktop-amd64.iso\n" ++
        hex("bb") ++ "  zethro-os-1.0-server-amd64.iso\n";
    const bad = [_][]const u8{
        two,
        hex("cc") ++ "  zethro-verify-1.0.2-amd64\n" ++
            hex("aa") ++ "  zethro-os-1.0-desktop-amd64.iso\n",
        two ++ hex("cc") ++ "  zethro-verify-1.0.1-amd64\n",
        two ++ hex("cc") ++ "  ../zethro-verify-1.0.2-amd64\n",
        two ++ hex("cc") ++ "  zethro-verify-1.0.2-amd64\n" ++
            hex("dd") ++ "  zethro-verify-1.0.2-amd64\n",
        hex("aa") ++ "  ../x.iso\n" ++ hex("bb") ++ "  zethro-os-1.0-server-amd64.iso\n" ++
            hex("cc") ++ "  zethro-verify-1.0.2-amd64\n",
        hex("aa") ++ "  zethro-os-1.0-laptop-amd64.iso\n" ++
            hex("bb") ++ "  zethro-os-1.0-server-amd64.iso\n" ++
            hex("cc") ++ "  zethro-verify-1.0.2-amd64\n",
    };
    for (bad) |b| try testing.expectError(error.BadSums, verify.images(a.allocator(), b, "1.0.2"));
}

test "published verifier: a wrong checksum is refused, the right one accepted (D10.14, RL-08)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const bin = "zethro-verify-1.0.2-amd64";
    try tmp.dir.writeFile(testing.io, .{ .sub_path = bin, .data = "binary\n" });
    const path = try std.fmt.allocPrint(
        a.allocator(),
        ".zig-cache/tmp/{s}/zethro-verify-1.0.2-amd64",
        .{tmp.sub_path},
    );
    var out: std.Io.Writer.Allocating = .init(a.allocator());
    const c: verify.Ctx = .{
        .gpa = testing.allocator,
        .arena = a.allocator(),
        .io = testing.io,
        .w = &out.writer,
    };
    var d: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("binary\n", &d, .{});
    const right = try std.fmt.allocPrint(a.allocator(), "{x}", .{&d});
    try verify.checkVerifier(c, path, right);
    try testing.expectError(error.VerifierChecksum, verify.checkVerifier(c, path, hex("00")));
    try testing.expect(std.mem.indexOf(u8, out.written(), "does not match SHA256SUMS") != null);
}

test "sources: the zethro source of RP-02 at the address, with the fetched key" {
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    try verify.sources(&w.writer, "http://127.0.0.1:8411/", "/w/key.pgp");
    try testing.expectEqualStrings(
        "Types: deb\nURIs: http://127.0.0.1:8411/\nSuites: zethro\nComponents: main\n" ++
            "Signed-By: /w/key.pgp\n",
        w.written(),
    );
}

test "majorMinor: the image names' version of the release" {
    var buf: [16]u8 = undefined;
    try testing.expectEqualStrings("0.9", try verify.majorMinor(&buf, "0.9.1"));
}

test "siteLinks: the site's links below the release's images, as files verified (RL-08)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const page =
        \\<a href="http://127.0.0.1:8411/images/0.9.1/zethro-os-0.9-server-amd64.iso">s</a>
        \\<a href="install.html">i</a><a href="http://127.0.0.1:8411/images/0.9.1/SHA256SUMS">c</a>
        \\
    ;
    const got = try verify.siteLinks(a.allocator(), page, "http://127.0.0.1:8411/images/0.9.1/");
    try testing.expectEqual(@as(usize, 2), got.len);
    try testing.expectEqualStrings("zethro-os-0.9-server-amd64.iso", got[0]);
    try testing.expectEqualStrings("SHA256SUMS", got[1]);
    const out = try verify.siteLinks(
        a.allocator(),
        "<a href=\"http://127.0.0.1:8411/x/../y\">",
        "http://127.0.0.1:8411/",
    );
    try testing.expectEqualStrings("x/../y", out[0]);
}

test "linksCover: the site links each verified file and nothing else below the images" {
    const verified = [_][]const u8{
        "SHA256SUMS", "SHA256SUMS.sig", "k.pgp", "a.iso", "b.iso", "v",
    };
    try testing.expect(verify.linksCover(&verified, &verified));
    try testing.expect(!verify.linksCover(verified[0..4], &verified));
    const extra = [_][]const u8{
        "SHA256SUMS",
        "SHA256SUMS.sig",
        "k.pgp",
        "a.iso",
        "b.iso",
        "c.iso",
    };
    try testing.expect(!verify.linksCover(&extra, &verified));
}

test "verifierArgv: the key, the sums, the signature, the pin and the image (RL-08, RP-10)" {
    const got = verify.verifierArgv(
        "/v/zethro-verify",
        "k.pgp",
        "SHA256SUMS",
        "SHA256SUMS.sig",
        pin,
        "i.iso",
    );
    const want = [_][]const u8{
        "/v/zethro-verify", "--key",         "k.pgp", "--sums", "SHA256SUMS", "--sig",
        "SHA256SUMS.sig",   "--fingerprint", pin,     "i.iso",
    };
    try testing.expectEqual(want.len, got.len);
    for (want, got) |w, g| try testing.expectEqualStrings(w, g);
}

const pin = "2E86F711F7565CB0060620968986AD054C013545";
