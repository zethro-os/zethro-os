// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The image's package repository with its pool (03-installer IN-07), as debian-cd writes
//! one: a stanza per pool file, the component Release of a component the netinst lacks, and
//! `dists/trixie/Release` with every component and the digests of the indexes rewritten.
//!
//! Invariants: the base's lines for an index this build rewrites are dropped from every
//! digest section, so no stale digest stays; every other line of the base Release is kept.

const std = @import("std");
const Io = std.Io;

pub const components = [_][]const u8{ "main", "contrib", "non-free", "non-free-firmware" };

/// The component of `pool/<component>/...`, or null for anything else.
pub fn componentOf(filename: []const u8) ?[]const u8 {
    const rest = if (std.mem.startsWith(u8, filename, "pool/")) filename[5..] else return null;
    const slash = std.mem.indexOfScalar(u8, rest, '/') orelse return null;
    for (components) |c| if (std.mem.eql(u8, rest[0..slash], c)) return c;
    return null;
}

/// One stanza of `Packages`: the control fields, the file's place, size and digests.
pub fn stanza(
    w: *Io.Writer,
    control: []const u8,
    filename: []const u8,
    size: u64,
    md5: [16]u8,
    sha: [32]u8,
) Io.Writer.Error!void {
    try w.print("{s}\nFilename: {s}\nSize: {d}\nMD5sum: {x}\nSHA256: {x}\n\n", .{
        std.mem.trimEnd(u8, control, "\n"), filename, size, &md5, &sha,
    });
}

/// An index this build writes, its path below `dists/trixie` and its bytes.
pub const Index = struct { path: []const u8, data: []const u8 };

const Section = enum { MD5Sum, SHA1, SHA256, SHA512 };

fn digestLine(w: *Io.Writer, s: Section, i: Index) Io.Writer.Error!void {
    const H = std.crypto.hash;
    switch (s) {
        inline else => |tag| {
            const Hash = switch (tag) {
                .MD5Sum => H.Md5,
                .SHA1 => H.Sha1,
                .SHA256 => H.sha2.Sha256,
                .SHA512 => H.sha2.Sha512,
            };
            var d: [Hash.digest_length]u8 = undefined;
            Hash.hash(i.data, &d, .{});
            try w.print(" {x} {d} {s}\n", .{ &d, i.data.len, i.path });
        },
    }
}

fn rewritten(line: []const u8, indexes: []const Index) bool {
    const path = line[(std.mem.lastIndexOfScalar(u8, line, ' ') orelse return false) + 1 ..];
    for (indexes) |i| if (std.mem.eql(u8, i.path, path)) return true;
    return false;
}

/// `base` with `Components` the union of its own and `used`, in Debian's order, and in each
/// digest section the base's lines but those of `indexes`, then the lines of `indexes`.
pub fn release(
    w: *Io.Writer,
    base: []const u8,
    used: []const []const u8,
    indexes: []const Index,
) Io.Writer.Error!void {
    var section: ?Section = null;
    var lines = std.mem.splitScalar(u8, std.mem.trimEnd(u8, base, "\n"), '\n');
    while (lines.next()) |line| {
        if (line.len > 0 and line[0] == ' ') {
            if (!rewritten(line, indexes)) try w.print("{s}\n", .{line});
            continue;
        }
        if (section) |s| for (indexes) |i| try digestLine(w, s, i);
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse line.len;
        section = std.meta.stringToEnum(Section, line[0..colon]);
        if (std.mem.startsWith(u8, line, "Components:")) {
            try w.writeAll("Components:");
            for (components) |c| {
                var wanted = hasWord(line["Components:".len..], c);
                for (used) |u| wanted = wanted or std.mem.eql(u8, u, c);
                if (wanted) try w.print(" {s}", .{c});
            }
            try w.writeByte('\n');
        } else try w.print("{s}\n", .{line});
    }
    if (section) |s| for (indexes) |i| try digestLine(w, s, i);
}

fn hasWord(list: []const u8, word: []const u8) bool {
    var it = std.mem.tokenizeScalar(u8, list, ' ');
    while (it.next()) |x| if (std.mem.eql(u8, x, word)) return true;
    return false;
}

/// The component Release of `component`, from the netinst's of main.
pub fn componentRelease(w: *Io.Writer, main: []const u8, component: []const u8) !void {
    var lines = std.mem.splitScalar(u8, std.mem.trimEnd(u8, main, "\n"), '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "Component:")) {
            try w.print("Component: {s}\n", .{component});
        } else try w.print("{s}\n", .{line});
    }
}

test {
    _ = @import("image_repo_test.zig");
}
