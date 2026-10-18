// SPDX-License-Identifier: BSD-2-Clause
//! The QEMU machine protocol client of the matrix runner (09-testing sec. 3): `screendump`
//! of a cell's screen to a PNG file, over the cell's own Unix socket.
//!
//! Invariants: the file name is a path the runner built from validated parts, checked again
//! here against a small allow-list before it enters a JSON string, so it needs no escaping
//! (SC-02); a reply is read line by line, events skipped, and only `return` counts as done.

const std = @import("std");
const Io = std.Io;

pub const Error = error{ BadPath, Refused, Closed, TooLong };

/// `{"execute":"screendump",...}` with the PNG format, one line.
pub fn screendumpCommand(w: *Io.Writer, path: []const u8) (Io.Writer.Error || Error)!void {
    _ = w;
    _ = path;
    return error.BadPath;
}

/// `A-Za-z0-9`, `/`, `.`, `_`, `-`; no `..`; at most 255 bytes.
pub fn safePath(path: []const u8) bool {
    _ = path;
    return false;
}

pub const Reply = enum { done, failed, other };

/// What one line from QEMU says: the answer to the last command, its error, or something
/// else (the greeting, an event).
pub fn reply(line: []const u8) Reply {
    _ = line;
    return .other;
}

const testing = std.testing;

test "screendumpCommand: one JSON line with the PNG format" {
    var buf: [256]u8 = undefined;
    var w: Io.Writer = .fixed(&buf);
    try screendumpCommand(&w, "zig-out/test/bios-desktop-fresh-login.png");
    try testing.expectEqualStrings(
        "{\"execute\":\"screendump\",\"arguments\":{\"filename\":" ++
            "\"zig-out/test/bios-desktop-fresh-login.png\",\"format\":\"png\"}}\n",
        w.buffered(),
    );
}

test "screendumpCommand refuses a path that would need escaping or leaves its directory" {
    var buf: [256]u8 = undefined;
    var w: Io.Writer = .fixed(&buf);
    for ([_][]const u8{ "a\"b.png", "a\\b.png", "../x.png", "a b.png", "", "x\n" }) |p|
        try testing.expectError(error.BadPath, screendumpCommand(&w, p));
}

test "reply: return is done, error failed, greeting and events other" {
    try testing.expectEqual(Reply.done, reply("{\"return\": {}}"));
    try testing.expectEqual(Reply.failed, reply("{\"error\": {\"class\": \"GenericError\"}}"));
    try testing.expectEqual(Reply.other, reply("{\"QMP\": {\"version\": {}}}"));
    try testing.expectEqual(Reply.other, reply("{\"timestamp\": {}, \"event\": \"RESET\"}"));
}
