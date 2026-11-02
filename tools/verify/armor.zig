// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! zethro-verify: CRC24 and ASCII armor (RFC 9580 sections 6.1, 6.2).

const std = @import("std");
const base = @import("base.zig");

// ---------- CRC24 (RFC 9580 section 6.1) ----------
pub fn crc24(data: []const u8) u32 {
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

pub const Armored = struct { body: []u8, crc_ok: bool };

pub fn armorDecode(alloc: std.mem.Allocator, text: []const u8) !Armored {
    var state: enum { begin, hdr, body, done } = .begin;
    var b64 = std.ArrayList(u8).empty;
    defer b64.deinit(alloc);
    var crc_str: ?[]const u8 = null;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        const line = base.stripCR(raw);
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

test "crc24 vectors" {
    try std.testing.expectEqual(@as(u32, 0xB704CE), crc24(""));
    try std.testing.expectEqual(@as(u32, 0xF25713), crc24("a"));
}
