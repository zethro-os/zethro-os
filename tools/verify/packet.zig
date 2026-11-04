// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! zethro-verify: OpenPGP packets, the public key and the signature (RFC 9580 section 4).

const std = @import("std");

pub const Packet = struct { tag: u8, body: []const u8 };

pub fn walkPackets(alloc: std.mem.Allocator, buf: []const u8) ![]Packet {
    var list = std.ArrayList(Packet).empty;
    errdefer list.deinit(alloc);
    var pos: usize = 0;
    while (pos < buf.len) {
        const b = buf[pos];
        if (b & 0x80 == 0) return error.BadHeader;
        pos += 1;
        var tag: u8 = 0;
        var len: usize = 0;
        if (b & 0x40 != 0) {
            // New format: tag in bits 0..5, one, two or five length bytes.
            tag = b & 0x3F;
            if (pos >= buf.len) return error.Truncated;
            const l0 = buf[pos];
            pos += 1;
            if (l0 < 192) {
                len = l0;
            } else if (l0 < 224) {
                if (pos >= buf.len) return error.Truncated;
                len = (@as(usize, l0 - 192) << 8) + buf[pos] + 192;
                pos += 1;
            } else if (l0 == 255) {
                if (pos + 4 > buf.len) return error.Truncated;
                len = std.mem.readInt(u32, buf[pos..][0..4], .big);
                pos += 4;
            } else return error.PartialLength;
        } else {
            // Old format: tag in bits 2..5, length type in bits 0..1.
            tag = (b >> 2) & 0x0F;
            switch (b & 0x03) {
                0 => {
                    if (pos + 1 > buf.len) return error.Truncated;
                    len = buf[pos];
                    pos += 1;
                },
                1 => {
                    if (pos + 2 > buf.len) return error.Truncated;
                    len = std.mem.readInt(u16, buf[pos..][0..2], .big);
                    pos += 2;
                },
                2 => {
                    if (pos + 4 > buf.len) return error.Truncated;
                    len = std.mem.readInt(u32, buf[pos..][0..4], .big);
                    pos += 4;
                },
                else => return error.PartialLength,
            }
        }
        if (pos + len > buf.len) return error.Truncated;
        try list.append(alloc, .{ .tag = tag, .body = buf[pos .. pos + len] });
        pos += len;
    }
    return try list.toOwnedSlice(alloc);
}

pub fn readMPI(body: []const u8, pos: *usize) ![]const u8 {
    if (pos.* + 2 > body.len) return error.Truncated;
    const bits = std.mem.readInt(u16, body[pos.*..][0..2], .big);
    pos.* += 2;
    const nb = (@as(usize, bits) + 7) / 8;
    if (pos.* + nb > body.len) return error.Truncated;
    const out = body[pos.* .. pos.* + nb];
    pos.* += nb;
    return out;
}
pub const KeyInfo = struct { fp: [20]u8, pubkey: [32]u8 };

pub fn parseKey(body: []const u8) !KeyInfo {
    if (body.len < 6) return error.Truncated;
    if (body.len > 0xFFFF) return error.TooLong;
    if (body[0] != 4) return error.BadVersion;
    const algo = body[5];
    // Only EdDSA legacy (22) with the Ed25519 OID. Algorithm 27 has a different
    // layout and the Zethro key is 22, so it is refused rather than guessed at.
    if (algo != 22) return error.BadAlgo;
    // The curve OID is one length byte then the OID bytes, not an MPI.
    var pos: usize = 6;
    if (pos >= body.len) return error.Truncated;
    const olen: usize = body[pos];
    pos += 1;
    if (pos + olen > body.len) return error.Truncated;
    const oid = body[pos .. pos + olen];
    pos += olen;
    const want = [_]u8{ 0x2B, 0x06, 0x01, 0x04, 0x01, 0xDA, 0x47, 0x0F, 0x01 };
    if (!std.mem.eql(u8, oid, &want)) return error.BadOid;
    const point = try readMPI(body, &pos);
    if (point.len != 33 or point[0] != 0x40) return error.BadPoint;

    // v4 fingerprint: SHA-1 over 0x99, two-byte body length, body.
    var h = std.crypto.hash.Sha1.init(.{});
    const p = [3]u8{ 0x99, @intCast(body.len >> 8), @intCast(body.len & 0xFF) };
    h.update(&p);
    h.update(body);
    var fp: [20]u8 = undefined;
    h.final(&fp);
    var pk: [32]u8 = undefined;
    @memcpy(&pk, point[1..33]);
    return .{ .fp = fp, .pubkey = pk };
}

// ---------- Signature packet ----------
pub const SigInfo = struct {
    sig_type: u8,
    hash_algo: u8,
    trailer: []const u8,
    prefix: [2]u8,
    sig: [64]u8,
};

// An MPI drops leading zero bytes; pad back to 32 on the left.
pub fn mpiTo32(m: []const u8) ![32]u8 {
    if (m.len > 32) return error.TooLong;
    var out: [32]u8 = @splat(0);
    @memcpy(out[32 - m.len ..], m);
    return out;
}

pub fn parseSig(body: []const u8) !SigInfo {
    if (body.len < 6) return error.Truncated;
    if (body[0] != 4) return error.BadVersion;
    const stype = body[1];
    const pk = body[2];
    const ha = body[3];
    if (pk != 22) return error.BadPkAlgo;
    if (ha != 8 and ha != 10) return error.BadHashAlgo;
    if (stype != 0x00 and stype != 0x01) return error.BadSigType;
    const hlen = std.mem.readInt(u16, body[4..][0..2], .big);
    const hend = 6 + @as(usize, hlen);
    if (hend > body.len) return error.Truncated;
    const trailer = body[0..hend]; // version through hashed subpackets
    var pos: usize = hend;
    if (pos + 2 > body.len) return error.Truncated;
    const ulen = std.mem.readInt(u16, body[pos..][0..2], .big);
    pos += 2;
    if (pos + @as(usize, ulen) > body.len) return error.Truncated;
    pos += ulen; // unhashed subpackets, skipped
    if (pos + 2 > body.len) return error.Truncated;
    const prefix = [2]u8{ body[pos], body[pos + 1] };
    pos += 2;
    const r = try mpiTo32(try readMPI(body, &pos));
    const s = try mpiTo32(try readMPI(body, &pos));
    var sig: [64]u8 = undefined;
    @memcpy(sig[0..32], &r);
    @memcpy(sig[32..64], &s);
    return .{
        .sig_type = stype,
        .hash_algo = ha,
        .trailer = trailer,
        .prefix = prefix,
        .sig = sig,
    };
}

test "mpi left padding" {
    const m = [_]u8{ 0x01, 0x02 };
    const p = try mpiTo32(&m);
    try std.testing.expectEqual(@as(u8, 0), p[0]);
    try std.testing.expectEqual(@as(u8, 0x01), p[30]);
    try std.testing.expectEqual(@as(u8, 0x02), p[31]);
}

test "truncated packet is refused" {
    const buf = [_]u8{ 0xC2, 0x10, 0x04 };
    try std.testing.expectError(error.Truncated, walkPackets(std.testing.allocator, &buf));
}
