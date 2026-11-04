// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! zethro-verify: the clearsigned InRelease (RFC 9580 section 7).

const std = @import("std");
const base = @import("base.zig");

pub const Clear = struct { doc: []u8, sig_block: []const u8 };

// Canonical text: dash-unescaped, trailing blanks stripped, CRLF between lines,
// no line ending after the last line.
pub fn extractCleartext(alloc: std.mem.Allocator, text: []const u8) !Clear {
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
        var line = base.stripCR(raw);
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

test "cleartext canonical form drops the final line ending" {
    const t = "-----BEGIN PGP SIGNED MESSAGE-----\nHash: SHA512\n\nOrigin: Zethro  \n" ++
        "- -- dash\nlast\n-----BEGIN PGP SIGNATURE-----\nx\n-----END PGP SIGNATURE-----\n";
    const c = try extractCleartext(std.testing.allocator, t);
    defer std.testing.allocator.free(c.doc);
    try std.testing.expectEqualStrings("Origin: Zethro\r\n-- dash\r\nlast", c.doc);
}
