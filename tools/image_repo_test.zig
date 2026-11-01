// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `image_repo.zig` (03-installer IN-07), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const repo = @import("image_repo.zig");

const testing = std.testing;

fn has(text: []const u8, s: []const u8) bool {
    return std.mem.indexOf(u8, text, s) != null;
}

test "componentOf: the component of a pool file name, one of the four" {
    try testing.expectEqualStrings("main", repo.componentOf("pool/main/x/xfce4/x.deb").?);
    try testing.expectEqualStrings("non-free", repo.componentOf("pool/non-free/g/g/g.deb").?);
    const fw = "pool/non-free-firmware/f/firmware-x/f.deb";
    try testing.expectEqualStrings("non-free-firmware", repo.componentOf(fw).?);
    try testing.expect(repo.componentOf("pool/updates/x/x.deb") == null);
    try testing.expect(repo.componentOf("dists/main/x.deb") == null);
}

test "stanza: the control fields, then Filename, Size, MD5sum and SHA256, as debian-cd" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const md5: [16]u8 = @splat(0x11);
    const sha: [32]u8 = @splat(0x22);
    const file = "pool/main/x/xfce4/x.deb";
    try repo.stanza(&out.writer, "Package: xfce4\nVersion: 4.20\n\n", file, 9, md5, sha);
    const want = "Package: xfce4\nVersion: 4.20\nFilename: " ++ file ++ "\nSize: 9\n" ++
        "MD5sum: 11111111111111111111111111111111\n" ++
        "SHA256: 2222222222222222222222222222222222222222222222222222222222222222\n\n";
    try testing.expectEqualStrings(want, out.written());
}

const pk = "main/binary-amd64/Packages";
const di = "main/debian-installer/binary-amd64/Packages.gz";
const base_release = "Origin: Debian\nLabel: Debian\nSuite: stable\nVersion: 13.7\n" ++
    "Codename: trixie\nArchitectures: amd64\nComponents: main contrib\n" ++
    "Description: Debian 13.7 Released 12 September 2026\n" ++
    "MD5Sum:\n 3915f539f2d11dd1a921026b14a314db   364261 " ++ pk ++ "\n" ++
    " e0c186272f37d14ab326995ef803de79    37265 " ++ di ++ "\n" ++
    "SHA1:\n 05bffb10ba8a9bac3875440b13117b8a9cbb4ba2   364261 " ++ pk ++ "\n" ++
    "SHA256:\n aae3f3e8e9398241846a7d50bc61338a545cf0e4ad278bc759d90b658836dbac   364261 " ++
    pk ++ "\nSHA512:\n 00   364261 " ++ pk ++ "\n";

test "release: every component, the rewritten indexes in every digest, the rest kept" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const indexes = [_]repo.Index{
        .{ .path = pk, .data = "abc" },
        .{ .path = "non-free/binary-amd64/Packages", .data = "" },
    };
    try repo.release(&out.writer, base_release, &.{ "main", "non-free" }, &indexes);
    const r = out.written();
    try testing.expect(std.mem.startsWith(u8, r, "Origin: Debian\n"));
    try testing.expect(has(r, "\nComponents: main contrib non-free\n"));
    // The old digests of a rewritten index are gone; the untouched index keeps its line.
    try testing.expect(!has(r, "3915f539f2d11dd1a921026b14a314db"));
    try testing.expect(!has(r, "05bffb10ba8a9bac3875440b13117b8a9cbb4ba2"));
    try testing.expect(!has(r, " 00   364261"));
    try testing.expect(has(r, " e0c186272f37d14ab326995ef803de79    37265 " ++ di ++ "\n"));
    // MD5, SHA-1, SHA-256 and SHA-512 of "abc", size 3, in their sections.
    const md5 = " 900150983cd24fb0d6963f7d28e17f72 3 " ++ pk ++ "\n";
    try testing.expect(has(r, md5));
    try testing.expect(has(r, " a9993e364706816aba3e25717850c26c9cd0d89d 3 " ++ pk ++ "\n"));
    const sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
    try testing.expect(has(r, " " ++ sha256 ++ " 3 " ++ pk ++ "\n"));
    const sha512 = "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a" ++
        "2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f";
    try testing.expect(has(r, " " ++ sha512 ++ " 3 " ++ pk ++ "\n"));
    const empty = " d41d8cd98f00b204e9800998ecf8427e 0 non-free/binary-amd64/Packages\n";
    try testing.expect(has(r, empty));
    // Each section in its place: the new MD5 lines before `SHA1:`.
    try testing.expect(std.mem.indexOf(u8, r, md5).? < std.mem.indexOf(u8, r, "SHA1:").?);
}

test "componentRelease: the netinst's main Release with the component named" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const head = "Archive: stable\nOrigin: Debian\nLabel: Debian\nVersion: 13.7\n" ++
        "Acquire-By-Hash: yes\n";
    const main = head ++ "Component: main\nArchitecture: amd64\n";
    try repo.componentRelease(&out.writer, main, "non-free");
    const want = head ++ "Component: non-free\nArchitecture: amd64\n";
    try testing.expectEqualStrings(want, out.written());
}
