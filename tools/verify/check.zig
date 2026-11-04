// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! zethro-verify: the signed digest and the Ed25519 check (RFC 9580 section 5.2.4).

const std = @import("std");
const packet = @import("packet.zig");

// H(document || trailer || 0x04 0xFF || be32(trailer.len)), RFC 9580 section 5.2.4.
pub fn hashDoc(ha: u8, doc: []const u8, trailer: []const u8) [64]u8 {
    var out: [64]u8 = @splat(0);
    const t = [6]u8{
        0x04,                                 0xFF,
        @intCast((trailer.len >> 24) & 0xFF), @intCast((trailer.len >> 16) & 0xFF),
        @intCast((trailer.len >> 8) & 0xFF),  @intCast(trailer.len & 0xFF),
    };
    if (ha == 8) {
        var h = std.crypto.hash.sha2.Sha256.init(.{});
        h.update(doc);
        h.update(trailer);
        h.update(&t);
        h.final(out[0..32]);
    } else {
        var h = std.crypto.hash.sha2.Sha512.init(.{});
        h.update(doc);
        h.update(trailer);
        h.update(&t);
        h.final(&out);
    }
    return out;
}

pub fn verifyDoc(pubkey: [32]u8, si: packet.SigInfo, doc: []const u8) bool {
    const digest = hashDoc(si.hash_algo, doc, si.trailer);
    if (digest[0] != si.prefix[0] or digest[1] != si.prefix[1]) return false;
    const pk = std.crypto.sign.Ed25519.PublicKey.fromBytes(pubkey) catch return false;
    const sg = std.crypto.sign.Ed25519.Signature.fromBytes(si.sig);
    const dlen: usize = if (si.hash_algo == 8) 32 else 64;
    sg.verify(digest[0..dlen], pk) catch return false;
    return true;
}

test "ed25519 rfc 8032 vector 1, and a flipped bit fails" {
    const pk_hex = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a";
    const sig_hex = "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555f" ++
        "b8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b";
    var pk: [32]u8 = undefined;
    var sg: [64]u8 = undefined;
    _ = try std.fmt.hexToBytes(&pk, pk_hex);
    _ = try std.fmt.hexToBytes(&sg, sig_hex);
    const key = try std.crypto.sign.Ed25519.PublicKey.fromBytes(pk);
    const sig = std.crypto.sign.Ed25519.Signature.fromBytes(sg);
    try sig.verify("", key);
    sg[0] ^= 1;
    const bad = std.crypto.sign.Ed25519.Signature.fromBytes(sg);
    try std.testing.expectError(error.SignatureVerificationFailed, bad.verify("", key));
}
