// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `include NAME` of the expectation format (09-testing sec. 3), split from `expect.zig` in
//! D08.2: each such line replaced by `parts/NAME.part` beside the file.
//!
//! Invariants: NAME passes the allow-list of `a-z`, `0-9`, `-` before it becomes a path
//! (SC-01); a part includes nothing; reads stay below the file's directory (SC-11).

const std = @import("std");
const expect = @import("expect.zig");
const max_name = expect.max_name;
const max_file_bytes = expect.max_file_bytes;

/// `include NAME` lines replaced by `parts/NAME.part` below `dir`; a part
/// includes nothing. The result is `gpa`'s.
pub fn expand(gpa: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, text: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        const last = it.peek() == null;
        if (last and raw.len == 0) break;
        const line = std.mem.trim(u8, raw, " \t");
        if (std.mem.startsWith(u8, line, "include ")) {
            const part = try readPart(gpa, io, dir, std.mem.trim(u8, line[8..], " \t"));
            defer gpa.free(part);
            try out.appendSlice(gpa, part);
        } else try out.appendSlice(gpa, raw);
        if (!last) try out.append(gpa, '\n');
    }
    return out.toOwnedSlice(gpa);
}

fn readPart(gpa: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, name: []const u8) ![]u8 {
    if (name.len == 0 or name.len > max_name) return error.BadName;
    for (name) |c| if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and c != '-')
        return error.BadName;
    var buf: [max_name + 16]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "parts/{s}.part", .{name});
    const text = try dir.readFileAlloc(io, path, gpa, .limited(max_file_bytes));
    errdefer gpa.free(text);
    var lines_it = std.mem.splitScalar(u8, text, '\n');
    while (lines_it.next()) |l| if (std.mem.startsWith(u8, std.mem.trim(u8, l, " \t"), "include"))
        return error.NestedInclude;
    return text;
}

/// 09-testing sec. 3, 08-pipeline RL-10: `@VERSION@` replaced by `version`, the version of
/// `build.zig.zon`, of digits, dots, `+` and `~` alone. The result is `gpa`'s.
pub fn withVersion(gpa: std.mem.Allocator, text: []const u8, version: []const u8) ![]u8 {
    if (version.len == 0 or version.len > 32) return error.BadVersion;
    for (version) |c| if (!std.ascii.isDigit(c) and c != '.' and c != '+' and c != '~')
        return error.BadVersion;
    return std.mem.replaceOwned(u8, gpa, text, "@VERSION@", version);
}
