// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//
// zethro-verify: verify a Zethro release with the release key and nothing else.
// Detached: --key KEY.asc --sums SHA256SUMS --sig SHA256SUMS.sig [FILE...]
// Clearsigned: --key KEY.asc --inrelease InRelease
// Exit codes: 0 ok, 1 signature invalid, 2 checksum mismatch, 3 wrong key,
// 4 malformed input, 5 file not found.

const std = @import("std");

const MAX_INPUT: usize = 64 * 1024 * 1024;
const CHUNK: usize = 1024 * 1024;
const PINNED_FP_HEX = "2E86F711F7565CB0060620968986AD054C013545";

const ExitCode = enum(u8) { ok = 0, sig_invalid = 1, sum_mismatch = 2, fp_mismatch = 3, malformed = 4, not_found = 5 };

const Io = std.Io;
var stderr_buf: [4096]u8 = undefined;
var stdout_buf: [4096]u8 = undefined;
// The Io instance is process-wide; kept here so the exit helpers can flush.
var g_io: Io = undefined;

fn errExit(code: ExitCode, comptime fmt: []const u8, args: anytype) noreturn {
    var w = Io.File.stderr().writer(g_io, &stderr_buf);
    w.interface.print("error: " ++ fmt ++ "\n", args) catch {};
    w.interface.flush() catch {};
    std.process.exit(@backingInt(code));
}

fn exitWith(out: *Io.Writer, code: ExitCode) noreturn {
    out.flush() catch {};
    std.process.exit(@backingInt(code));
}

// Reads a whole file or exits; it never returns an error.
fn readFile(alloc: std.mem.Allocator, path: []const u8) []u8 {
    const f = Io.Dir.cwd().openFile(g_io, path, .{}) catch |e| errExit(.not_found, "open {s}: {t}", .{ path, e });
    defer f.close(g_io);
    var rbuf: [64 * 1024]u8 = undefined;
    var r = f.reader(g_io, &rbuf);
    return r.interface.allocRemaining(alloc, .limited(MAX_INPUT)) catch |e| errExit(.malformed, "read {s}: {t}", .{ path, e });
}

// ---------- CRC24 (RFC 9580 section 6.1) ----------
fn crc24(data: []const u8) u32 {
    var crc: u32 = 0xB704CE;
    for (data) |b| {
        crc ^= @as(u32, b) << 16;
        var i: u8 = 0;
        while (i < 8) : (i += 1) {
            crc <<= 1;
            if (crc & 0x1000000 != 0) crc ^= 0x1864CFB;
        }
    }
    return crc & 0xFFFFFF;
}

fn stripCR(l: []const u8) []const u8 {
    if (l.len > 0 and l[l.len - 1] == '\r') return l[0 .. l.len - 1];
    return l;
}

// ---------- Armor ----------
const Armored = struct { body: []u8, crc_ok: bool };

fn armorDecode(alloc: std.mem.Allocator, text: []const u8) !Armored {
    var state: enum { begin, hdr, body, done } = .begin;
    var b64 = std.ArrayList(u8).empty;
    defer b64.deinit(alloc);
    var crc_str: ?[]const u8 = null;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        const line = stripCR(raw);
        switch (state) {
            .begin => if (std.mem.startsWith(u8, line, "-----BEGIN PGP")) {
                state = .hdr;
            },
            .hdr => if (line.len == 0) {
                state = .body;
            },
            .body => {
                if (line.len > 0 and line[0] == '=') {
                    crc_str = line[1..];
                    state = .done;
                } else if (std.mem.startsWith(u8, line, "-----END PGP")) {
                    return error.NoCrc;
                } else try b64.appendSlice(alloc, line);
            },
            .done => {},
        }
    }
    if (state != .done) return error.NoEnd;
    const cs = crc_str orelse return error.NoCrc;
    if (cs.len != 4) return error.BadCrcLen;
    const dec = std.base64.standard.Decoder;
    const n = try dec.calcSizeForSlice(b64.items);
    const body = try alloc.alloc(u8, n);
    errdefer alloc.free(body);
    try dec.decode(body, b64.items);
    var cb: [3]u8 = undefined;
    try dec.decode(&cb, cs);
    const expect = (@as(u32, cb[0]) << 16) | (@as(u32, cb[1]) << 8) | @as(u32, cb[2]);
    return .{ .body = body, .crc_ok = expect == crc24(body) };
}

// ---------- Packets (RFC 9580 section 4.2) ----------
const Packet = struct { tag: u8, body: []const u8 };

fn walkPackets(alloc: std.mem.Allocator, buf: []const u8) ![]Packet {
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

fn readMPI(body: []const u8, pos: *usize) ![]const u8 {
    if (pos.* + 2 > body.len) return error.Truncated;
    const bits = std.mem.readInt(u16, body[pos.*..][0..2], .big);
    pos.* += 2;
    const nb = (@as(usize, bits) + 7) / 8;
    if (pos.* + nb > body.len) return error.Truncated;
    const out = body[pos.* .. pos.* + nb];
    pos.* += nb;
    return out;
}

// ---------- Public key + v4 fingerprint ----------
const KeyInfo = struct { fp: [20]u8, pubkey: [32]u8 };

fn parseKey(body: []const u8) !KeyInfo {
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
const SigInfo = struct { sig_type: u8, hash_algo: u8, trailer: []const u8, prefix: [2]u8, sig: [64]u8 };

// An MPI drops leading zero bytes; pad back to 32 on the left.
fn mpiTo32(m: []const u8) ![32]u8 {
    if (m.len > 32) return error.TooLong;
    var out: [32]u8 = @splat(0);
    @memcpy(out[32 - m.len ..], m);
    return out;
}

fn parseSig(body: []const u8) !SigInfo {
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
    return .{ .sig_type = stype, .hash_algo = ha, .trailer = trailer, .prefix = prefix, .sig = sig };
}

// ---------- Hash + verify ----------
// H(document || trailer || 0x04 0xFF || be32(trailer.len)), RFC 9580 section 5.2.4.
fn hashDoc(ha: u8, doc: []const u8, trailer: []const u8) [64]u8 {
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

fn verifyDoc(pubkey: [32]u8, si: SigInfo, doc: []const u8) bool {
    const digest = hashDoc(si.hash_algo, doc, si.trailer);
    if (digest[0] != si.prefix[0] or digest[1] != si.prefix[1]) return false;
    const pk = std.crypto.sign.Ed25519.PublicKey.fromBytes(pubkey) catch return false;
    const sg = std.crypto.sign.Ed25519.Signature.fromBytes(si.sig);
    const dlen: usize = if (si.hash_algo == 8) 32 else 64;
    sg.verify(digest[0..dlen], pk) catch return false;
    return true;
}

// ---------- SHA256SUMS ----------
const SumEntry = struct { hex: []const u8, name: []const u8 };

fn parseSums(alloc: std.mem.Allocator, text: []const u8) ![]SumEntry {
    var list = std.ArrayList(SumEntry).empty;
    errdefer list.deinit(alloc);
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        const line = stripCR(raw);
        if (line.len < 66) continue;
        if (line[64] != ' ') continue;
        if (line[65] != ' ' and line[65] != '*') continue;
        try list.append(alloc, .{ .hex = line[0..64], .name = line[66..] });
    }
    return try list.toOwnedSlice(alloc);
}

// Streams a file through SHA-256; null when it does not exist.
fn hashFile(alloc: std.mem.Allocator, path: []const u8) !?[32]u8 {
    const f = Io.Dir.cwd().openFile(g_io, path, .{}) catch |e| switch (e) {
        error.FileNotFound => return null,
        else => return e,
    };
    defer f.close(g_io);
    var h = std.crypto.hash.sha2.Sha256.init(.{});
    const buf = try alloc.alloc(u8, CHUNK);
    defer alloc.free(buf);
    var rbuf: [64 * 1024]u8 = undefined;
    var r = f.reader(g_io, &rbuf);
    while (true) {
        const n = try r.interface.readSliceShort(buf);
        if (n == 0) break;
        h.update(buf[0..n]);
        if (n < buf.len) break;
    }
    var out: [32]u8 = undefined;
    h.final(&out);
    return out;
}

// ---------- Clearsigned InRelease (RFC 9580 section 7) ----------
const Clear = struct { doc: []u8, sig_block: []const u8 };

// Canonical text: dash-unescaped, trailing blanks stripped, CRLF between lines,
// no line ending after the last line.
fn extractCleartext(alloc: std.mem.Allocator, text: []const u8) !Clear {
    const begin_marker = "-----BEGIN PGP SIGNED MESSAGE-----";
    const sig_begin = "-----BEGIN PGP SIGNATURE-----";
    const end_marker = "-----END PGP SIGNATURE-----";
    const bpos = std.mem.indexOf(u8, text, begin_marker) orelse return error.NoHeader;
    const after_hdr = text[bpos + begin_marker.len ..];
    const sbeg = std.mem.indexOf(u8, after_hdr, sig_begin) orelse return error.NoSigBegin;
    const region = after_hdr[0..sbeg];
    const sig_rest = after_hdr[sbeg..];
    const epos = std.mem.indexOf(u8, sig_rest, end_marker) orelse return error.NoSigEnd;
    const sig_block = sig_rest[0 .. epos + end_marker.len];

    var out = std.ArrayList(u8).empty;
    errdefer out.deinit(alloc);
    var it = std.mem.splitScalar(u8, region, '\n');
    _ = it.next(); // the rest of the marker line
    var in_body = false;
    var first = true;
    while (it.next()) |raw| {
        var line = stripCR(raw);
        if (!in_body) {
            if (line.len == 0) in_body = true; // headers end at the blank line
            continue;
        }
        // The region ends with the newline before the signature block; that
        // last empty element is the final line ending and is not signed.
        if (it.peek() == null and line.len == 0) break;
        if (line.len >= 2 and line[0] == '-' and line[1] == ' ') line = line[2..];
        var end = line.len;
        while (end > 0 and (line[end - 1] == ' ' or line[end - 1] == '\t')) end -= 1;
        if (!first) try out.appendSlice(alloc, "\r\n");
        first = false;
        try out.appendSlice(alloc, line[0..end]);
    }
    return .{ .doc = try out.toOwnedSlice(alloc), .sig_block = sig_block };
}

// ---------- Loaders ----------
fn firstPacket(alloc: std.mem.Allocator, text: []const u8, tag: u8, what: []const u8) []const u8 {
    const a = armorDecode(alloc, text) catch errExit(.malformed, "{s}: armor decode failed", .{what});
    if (!a.crc_ok) errExit(.malformed, "{s}: CRC24 mismatch", .{what});
    const pkts = walkPackets(alloc, a.body) catch errExit(.malformed, "{s}: packet walk failed", .{what});
    defer alloc.free(pkts);
    for (pkts) |p| if (p.tag == tag) return p.body;
    errExit(.malformed, "{s}: no packet with tag {d}", .{ what, tag });
}

fn loadKey(alloc: std.mem.Allocator, path: []const u8) KeyInfo {
    const text = readFile(alloc, path);
    defer alloc.free(text);
    return parseKey(firstPacket(alloc, text, 6, "key")) catch errExit(.malformed, "key: bad public-key packet", .{});
}

fn loadSigFromArmor(alloc: std.mem.Allocator, text: []const u8, what: []const u8) SigInfo {
    return parseSig(firstPacket(alloc, text, 2, what)) catch errExit(.malformed, "{s}: bad signature packet", .{what});
}

fn usage() noreturn {
    errExit(.malformed, "usage: zethro-verify --key FILE --sums SHA256SUMS --sig SHA256SUMS.sig [FILE...]\n" ++
        "       zethro-verify --key FILE --inrelease InRelease\n" ++
        "       [--fingerprint HEX] pins another key, for test keys", .{});
}

// ---------- Main ----------
pub fn main(init: std.process.Init) !void {
    g_io = init.io;
    const alloc = std.heap.page_allocator;
    var out_w = Io.File.stdout().writer(g_io, &stdout_buf);
    const out = &out_w.interface;

    var args = init.minimal.args.iterate();
    _ = args.next();
    var key_path: ?[]const u8 = null;
    var sig_path: ?[]const u8 = null;
    var sums_path: ?[]const u8 = null;
    var inrelease_path: ?[]const u8 = null;
    var fp_override: ?[]const u8 = null;
    var files = std.ArrayList([]const u8).empty;
    defer files.deinit(alloc);

    while (args.next()) |arg| {
        if (std.mem.eql(u8, arg, "--key")) {
            key_path = args.next() orelse usage();
        } else if (std.mem.eql(u8, arg, "--sig")) {
            sig_path = args.next() orelse usage();
        } else if (std.mem.eql(u8, arg, "--sums")) {
            sums_path = args.next() orelse usage();
        } else if (std.mem.eql(u8, arg, "--inrelease")) {
            inrelease_path = args.next() orelse usage();
        } else if (std.mem.eql(u8, arg, "--fingerprint")) {
            fp_override = args.next() orelse usage();
        } else if (std.mem.startsWith(u8, arg, "--")) {
            usage();
        } else try files.append(alloc, arg);
    }
    const kp = key_path orelse usage();

    // The key is accepted only when it computes to the pinned fingerprint.
    const key = loadKey(alloc, kp);
    const fp_hex = std.fmt.bytesToHex(key.fp, .upper);
    const expected = fp_override orelse PINNED_FP_HEX;
    if (!std.ascii.eqlIgnoreCase(&fp_hex, expected))
        errExit(.fp_mismatch, "key fingerprint {s} is not {s}", .{ &fp_hex, expected });

    // Clearsigned path.
    if (inrelease_path) |ip| {
        const text = readFile(alloc, ip);
        defer alloc.free(text);
        const cs = extractCleartext(alloc, text) catch errExit(.malformed, "{s}: not a clearsigned file", .{ip});
        defer alloc.free(cs.doc);
        const si = loadSigFromArmor(alloc, cs.sig_block, "InRelease");
        if (si.sig_type != 0x01) errExit(.malformed, "InRelease: signature type 0x{X}, expected 0x01", .{si.sig_type});
        if (!verifyDoc(key.pubkey, si, cs.doc)) {
            try out.print("FAIL {s} signature invalid\n", .{ip});
            exitWith(out, .sig_invalid);
        }
        try out.print("ok {s}\n", .{ip});
        exitWith(out, .ok);
    }

    // Detached path.
    const sp = sig_path orelse usage();
    const spp = sums_path orelse usage();
    const sig_text = readFile(alloc, sp);
    defer alloc.free(sig_text);
    const si = loadSigFromArmor(alloc, sig_text, "signature");
    if (si.sig_type != 0x00) errExit(.malformed, "signature type 0x{X}, expected 0x00", .{si.sig_type});

    const sums_text = readFile(alloc, spp);
    defer alloc.free(sums_text);
    if (!verifyDoc(key.pubkey, si, sums_text)) {
        try out.print("FAIL {s} signature invalid\n", .{spp});
        exitWith(out, .sig_invalid);
    }
    try out.print("ok {s} signature\n", .{spp});

    const entries = try parseSums(alloc, sums_text);
    defer alloc.free(entries);

    var mismatch = false;
    var missing = false;
    if (files.items.len > 0) {
        for (files.items) |want| {
            var found: ?SumEntry = null;
            for (entries) |e| if (std.mem.eql(u8, e.name, want)) {
                found = e;
                break;
            };
            const e = found orelse {
                try out.print("FAIL {s} not in {s}\n", .{ want, spp });
                mismatch = true;
                continue;
            };
            checkOne(alloc, out, e, &mismatch, &missing);
        }
    } else {
        for (entries) |e| checkOne(alloc, out, e, &mismatch, &missing);
    }
    if (mismatch) exitWith(out, .sum_mismatch);
    if (missing) exitWith(out, .not_found);
    exitWith(out, .ok);
}

fn checkOne(alloc: std.mem.Allocator, out: *Io.Writer, e: SumEntry, mismatch: *bool, missing: *bool) void {
    const h = hashFile(alloc, e.name) catch {
        out.print("FAIL {s} read error\n", .{e.name}) catch {};
        mismatch.* = true;
        return;
    };
    const hv = h orelse {
        out.print("FAIL {s} not found\n", .{e.name}) catch {};
        missing.* = true;
        return;
    };
    const hex = std.fmt.bytesToHex(hv, .lower);
    if (!std.ascii.eqlIgnoreCase(&hex, e.hex)) {
        out.print("FAIL {s} sha256 mismatch\n", .{e.name}) catch {};
        mismatch.* = true;
    } else out.print("ok {s}\n", .{e.name}) catch {};
}

// ---------- Tests ----------
test "crc24 vectors" {
    try std.testing.expectEqual(@as(u32, 0xB704CE), crc24(""));
    try std.testing.expectEqual(@as(u32, 0xF25713), crc24("a"));
}

test "ed25519 rfc 8032 vector 1, and a flipped bit fails" {
    const pk_hex = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a";
    const sig_hex = "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b";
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

test "mpi left padding" {
    const m = [_]u8{ 0x01, 0x02 };
    const p = try mpiTo32(&m);
    try std.testing.expectEqual(@as(u8, 0), p[0]);
    try std.testing.expectEqual(@as(u8, 0x01), p[30]);
    try std.testing.expectEqual(@as(u8, 0x02), p[31]);
}

test "sums parser accepts both separators" {
    const t = "0000000000000000000000000000000000000000000000000000000000000000  a.iso\n" ++
        "1111111111111111111111111111111111111111111111111111111111111111 *b.iso\nnot a line\n";
    const e = try parseSums(std.testing.allocator, t);
    defer std.testing.allocator.free(e);
    try std.testing.expectEqual(@as(usize, 2), e.len);
    try std.testing.expectEqualStrings("a.iso", e[0].name);
    try std.testing.expectEqualStrings("b.iso", e[1].name);
}

test "cleartext canonical form drops the final line ending" {
    const t = "-----BEGIN PGP SIGNED MESSAGE-----\nHash: SHA512\n\nOrigin: Zethro  \n- -- dash\nlast\n-----BEGIN PGP SIGNATURE-----\nx\n-----END PGP SIGNATURE-----\n";
    const c = try extractCleartext(std.testing.allocator, t);
    defer std.testing.allocator.free(c.doc);
    try std.testing.expectEqualStrings("Origin: Zethro\r\n-- dash\r\nlast", c.doc);
}

test "truncated packet is refused" {
    const buf = [_]u8{ 0xC2, 0x10, 0x04 };
    try std.testing.expectError(error.Truncated, walkPackets(std.testing.allocator, &buf));
}
