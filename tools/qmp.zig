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
    if (!safePath(path)) return error.BadPath;
    const args = "\"arguments\":{{\"filename\":\"{s}\",\"format\":\"png\"}}";
    try w.print("{{\"execute\":\"screendump\"," ++ args ++ "}}\n", .{path});
}

/// `A-Za-z0-9`, `/`, `.`, `_`, `-`; no `..`; at most 255 bytes.
pub fn safePath(path: []const u8) bool {
    if (path.len == 0 or path.len > 255) return false;
    if (std.mem.indexOf(u8, path, "..") != null) return false;
    for (path) |c| {
        if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "/._-", c) == null)
            return false;
    }
    return true;
}

/// Connects to the QMP socket at `socket`, leaves the greeting's negotiation mode and saves
/// the screen to `path` as PNG. QEMU writes the file; the runner only names it.
pub fn screendump(io: Io, socket: []const u8, path: []const u8) !void {
    var cmd_buf: [512]u8 = undefined;
    var cmd: Io.Writer = .fixed(&cmd_buf);
    try screendumpCommand(&cmd, path);
    const address: Io.net.UnixAddress = try .init(socket);
    const stream = try address.connect(io);
    defer stream.close(io);
    var in_buf: [4096]u8 = undefined;
    var out_buf: [512]u8 = undefined;
    var in = stream.reader(io, &in_buf);
    var out = stream.writer(io, &out_buf);
    try out.interface.writeAll("{\"execute\":\"qmp_capabilities\"}\n");
    try out.interface.flush();
    try answer(&in.interface);
    try out.interface.writeAll(cmd.buffered());
    try out.interface.flush();
    try answer(&in.interface);
}

/// Reads lines until the answer to the last command; an error answer is `error.Refused`.
fn answer(r: *Io.Reader) !void {
    while (true) {
        const line = (r.takeDelimiter('\n') catch |err| switch (err) {
            error.StreamTooLong => return error.TooLong,
            else => return err,
        }) orelse return error.Closed;
        switch (reply(line)) {
            .done => return,
            .failed => return error.Refused,
            .other => {},
        }
    }
}

pub const Reply = enum { done, failed, other };

/// What one line from QEMU says: the answer to the last command, its error, or something
/// else (the greeting, an event).
pub fn reply(line: []const u8) Reply {
    if (std.mem.startsWith(u8, line, "{\"return\"")) return .done;
    if (std.mem.startsWith(u8, line, "{\"error\"")) return .failed;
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

test "sendKeyCommand: the keys pressed together, by QEMU key name" {
    var buf: [256]u8 = undefined;
    var w: Io.Writer = .fixed(&buf);
    try sendKeyCommand(&w, "meta_l-l");
    try std.testing.expectEqualStrings(
        "{\"execute\":\"send-key\",\"arguments\":{\"keys\":[" ++
            "{\"type\":\"qcode\",\"data\":\"meta_l\"},{\"type\":\"qcode\",\"data\":\"l\"}]}}\n",
        w.buffered(),
    );
}

test "validKeys: one to three names of a-z, 0-9, _" {
    try std.testing.expect(validKeys("ret"));
    try std.testing.expect(validKeys("ctrl-alt-f2"));
    for ([_][]const u8{ "", "a-b-c-d", "Meta_L", "a--b", "a\"b", "-a", "a-" }) |k|
        try std.testing.expect(!validKeys(k));
}
