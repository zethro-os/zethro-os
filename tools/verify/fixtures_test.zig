// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Tests of zethro-verify on a set signed with the rehearsal key (08-pipeline RL-09), a key
//! made for the purpose that signs nothing real: its public half, `SHA256SUMS` and its
//! detached signature, and a clear-signed `InRelease`. The release key signs no fixture.

const std = @import("std");
const base = @import("base.zig");
const armor = @import("armor.zig");
const packet = @import("packet.zig");
const check = @import("check.zig");
const clear = @import("clear.zig");
const sums = @import("sums.zig");
const main = @import("main.zig");
const load = @import("load.zig");

const testing = std.testing;
const rehearsal_fp = "87B8B9C55DE09DFED34435CE1786E5C6D64B5912";

const key_asc =
    \\-----BEGIN PGP PUBLIC KEY BLOCK-----
    \\
    \\mDMEauhlHRYJKwYBBAHaRw8BAQdAGMCFNxXbm5FvXrIAP3XIH2e+yfseb2Wlxf8M
    \\iI4EOrG0F1pldGhybyBPUyByZWhlYXJzYWwga2V5iJAEExYKADgWIQSHuLnFXeCd
    \\/tNENc4XhuXG1ktZEgUCauhlHQIbAwULCQgHAgYVCgkICwIEFgIDAQIeAQIXgAAK
    \\CRAXhuXG1ktZEmNAAQCAxL6+HsrdFwmwdEJSWIR69ED1UOtPMgAZUMUM/jj7gAEA
    \\+jn0dmrKeYCmsg9a9fwSaoVjOHYkaQRC3UbFZd+BEQs=
    \\=NrPb
    \\-----END PGP PUBLIC KEY BLOCK-----
    \\
;

const sums_text =
    \\26b09e93470460fbe3e57263935bd56266d0608d2e539b1c6dc59cd9f4bed73d  a.iso
    \\5ef0ca05d4a025bade3ecb1e9d57714944b9c70222e6335c6e82d0e51982a3ae  b.iso
    \\
;

const sums_sig =
    \\-----BEGIN PGP SIGNATURE-----
    \\
    \\iHUEABYKAB0WIQSHuLnFXeCd/tNENc4XhuXG1ktZEgUCauhlHQAKCRAXhuXG1ktZ
    \\EkURAP0Td5O+MNYsBCUPgosN3qPjhiqao/ZmpQzl6F1eZf3DNwD9GGr/Y+DiHmVK
    \\w89E6eBfroFi9GMnHxDV+Li7gAjBfwA=
    \\=VFC6
    \\-----END PGP SIGNATURE-----
    \\
;

const in_release =
    \\-----BEGIN PGP SIGNED MESSAGE-----
    \\Hash: SHA512
    \\
    \\Origin: Zethro OS
    \\Label: Zethro OS
    \\Suite: zethro
    \\Codename: zethro
    \\Version: 1.0.2
    \\Architectures: amd64 all
    \\Components: main
    \\SHA256:
    \\ - dash line
    \\-----BEGIN PGP SIGNATURE-----
    \\
    \\iHUEARYKAB0WIQSHuLnFXeCd/tNENc4XhuXG1ktZEgUCauhlNAAKCRAXhuXG1ktZ
    \\EmQ7AP9K9AxPYnkpRaOl8SfxY+dINvmHfMeo192OrAS4sZSVQwEAzReHw9sEr+vm
    \\3jMqtCQe27Yy03fVHyvkvEq+/5WSRw0=
    \\=ibhV
    \\-----END PGP SIGNATURE-----
    \\
;

fn rehearsalKey() !packet.KeyInfo {
    const a = try armor.armorDecode(testing.allocator, key_asc);
    defer testing.allocator.free(a.body);
    try testing.expect(a.crc_ok);
    const pkts = try packet.walkPackets(testing.allocator, a.body);
    defer testing.allocator.free(pkts);
    for (pkts) |p| if (p.tag == 6) return packet.parseKey(p.body);
    return error.NoKey;
}

// The signature keeps slices of its armor body, so the caller's arena owns it.
fn sigOf(arena: std.mem.Allocator, text: []const u8) !packet.SigInfo {
    const a = try armor.armorDecode(arena, text);
    try testing.expect(a.crc_ok);
    const pkts = try packet.walkPackets(arena, a.body);
    for (pkts) |p| if (p.tag == 2) return packet.parseSig(p.body);
    return error.NoSig;
}

test "the rehearsal key computes to its fingerprint, which is not the release key's" {
    const key = try rehearsalKey();
    const hex = std.fmt.bytesToHex(key.fp, .upper);
    try testing.expectEqualStrings(rehearsal_fp, &hex);
    try testing.expect(!std.ascii.eqlIgnoreCase(&hex, main.PINNED_FP_HEX));
}

test "the detached signature verifies the sums, and not a changed sums" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const key = try rehearsalKey();
    const si = try sigOf(arena.allocator(), sums_sig);
    try testing.expectEqual(@as(u8, 0x00), si.sig_type);
    try testing.expect(check.verifyDoc(key.pubkey, si, sums_text));
    const changed = try testing.allocator.dupe(u8, sums_text);
    defer testing.allocator.free(changed);
    changed[0] = if (changed[0] == '0') '1' else '0';
    try testing.expect(!check.verifyDoc(key.pubkey, si, changed));
}

test "a signature does not verify under another key" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const key = try rehearsalKey();
    var other = key.pubkey;
    other[0] ^= 1;
    const si = try sigOf(arena.allocator(), sums_sig);
    try testing.expect(!check.verifyDoc(other, si, sums_text));
}

test "the clear-signed InRelease verifies, and not with its text changed" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const key = try rehearsalKey();
    const cs = try clear.extractCleartext(testing.allocator, in_release);
    defer testing.allocator.free(cs.doc);
    const si = try sigOf(arena.allocator(), cs.sig_block);
    try testing.expectEqual(@as(u8, 0x01), si.sig_type);
    try testing.expect(check.verifyDoc(key.pubkey, si, cs.doc));
    try testing.expect(std.mem.startsWith(u8, cs.doc, "Origin: Zethro OS\r\nLabel:"));
    const at = std.mem.indexOf(u8, cs.doc, "1.0.2").?;
    cs.doc[at + 4] = '3';
    try testing.expect(!check.verifyDoc(key.pubkey, si, cs.doc));
}

test "the sums name two files, whose digests are those of the fixture files" {
    const e = try sums.parseSums(testing.allocator, sums_text);
    defer testing.allocator.free(e);
    try testing.expectEqual(@as(usize, 2), e.len);
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("zethro server fixture\n", &digest, .{});
    const hex = std.fmt.bytesToHex(digest, .lower);
    try testing.expectEqualStrings("a.iso", e[0].name);
    try testing.expectEqualStrings(&hex, e[0].hex);
}

test "hashFile: the digest of a file on disk, and none for a file that is not there" {
    base.g_io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.iso", .data = "zethro server fixture\n" });
    const path = try tmp.dir.realPathFileAlloc(testing.io, "a.iso", testing.allocator);
    defer testing.allocator.free(path);
    const got = (try sums.hashFile(testing.allocator, path)).?;
    const hex = std.fmt.bytesToHex(got, .lower);
    const e = try sums.parseSums(testing.allocator, sums_text);
    defer testing.allocator.free(e);
    try testing.expectEqualStrings(e[0].hex, &hex);
    const none = try sums.hashFile(testing.allocator, "/nonexistent/zethro-verify-fixture");
    try testing.expect(none == null);
}

test "a key is armored or binary: the armor decides, and both give the same key" {
    try testing.expect(load.isArmored(key_asc));
    try testing.expect(load.isArmored("\n -----BEGIN PGP PUBLIC KEY BLOCK-----\n"));
    const a = try armor.armorDecode(testing.allocator, key_asc);
    defer testing.allocator.free(a.body);
    try testing.expect(!load.isArmored(a.body));
    const pkts = try packet.walkPackets(testing.allocator, a.body);
    defer testing.allocator.free(pkts);
    const key = try packet.parseKey(pkts[0].body);
    try testing.expectEqual((try rehearsalKey()).fp, key.fp);
}
