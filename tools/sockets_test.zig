// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `sockets.zig` (09-testing MX-02), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const sockets = @import("sockets.zig");

const testing = std.testing;

const tcp_head = "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt" ++
    "   uid  timeout inode";

test "parseLine: /proc/net/tcp, addresses in host order hex, the state and the inode" {
    const line = "   0: 0100007F:2726 00000000:0000 0A 00000000:00000000 00:00000000 00000000" ++
        "  1001        0 123456 1 0000000000000000 100 0 0 10 0";
    const s = sockets.parseLine(.tcp, line).?;
    try testing.expectEqual(@as(u64, 123456), s.inode);
    var buf: [64]u8 = undefined;
    try testing.expectEqualStrings("127.0.0.1:10022", s.local.text(&buf));
    try testing.expect(s.listening);
    try testing.expect(sockets.parseLine(.tcp, tcp_head) == null);
}

test "parseLine: /proc/net/tcp6, the four words of an address" {
    const lo6 = "00000000000000000000000001000000";
    const any6 = "00000000000000000000000000000000";
    const line = "   1: " ++ lo6 ++ ":2726 " ++ any6 ++ ":0000" ++
        " 0A 00000000:00000000 00:00000000 00000000  1001        0 7 1 0 100 0 0 10 0";
    const s = sockets.parseLine(.tcp6, line).?;
    try testing.expect(s.local.loopback());
    try testing.expect(s.remote.unspecified());
}

test "allowed: loopback here, loopback or nothing there; anything else fails the cell" {
    const lo: sockets.Address = .{ .v4 = .{ 127, 0, 0, 1 }, .port = 10022 };
    const any: sockets.Address = .{ .v4 = .{ 0, 0, 0, 0 }, .port = 0 };
    const lan: sockets.Address = .{ .v4 = .{ 192, 168, 1, 20 }, .port = 443 };
    const S = sockets.Socket;
    const cases = [_]struct { S, bool }{
        .{ .{ .local = lo, .remote = any, .inode = 1, .listening = true }, true },
        .{ .{ .local = lo, .remote = lo, .inode = 2, .listening = false }, true },
        .{ .{ .local = lo, .remote = lan, .inode = 3, .listening = false }, false },
        .{ .{ .local = lan, .remote = any, .inode = 4, .listening = true }, false },
        .{ .{ .local = any, .remote = any, .inode = 5, .listening = true }, false },
    };
    for (cases) |c| try testing.expectEqual(c[1], sockets.allowed(c[0]));
}

test "inodeOf: the inode of a socket link of /proc/<pid>/fd, nothing for other links" {
    try testing.expectEqual(@as(?u64, 123456), sockets.inodeOf("socket:[123456]"));
    try testing.expectEqual(@as(?u64, null), sockets.inodeOf("/dev/null"));
    try testing.expectEqual(@as(?u64, null), sockets.inodeOf("socket:[x]"));
}

test "line: one line per socket for the cell's sockets file" {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const lo: sockets.Address = .{ .v4 = .{ 127, 0, 0, 1 }, .port = 10022 };
    const any: sockets.Address = .{ .v4 = .{ 0, 0, 0, 0 }, .port = 0 };
    const s: sockets.Socket = .{ .local = lo, .remote = any, .inode = 9, .listening = true };
    try sockets.line(&out.writer, .tcp, s);
    try testing.expectEqualStrings("tcp 127.0.0.1:10022 0.0.0.0:0 listen\n", out.written());
}

test "scan: this process's socket listening on loopback, read from /proc, sizes of 0 included" {
    const io = testing.io;
    const at: std.Io.net.IpAddress = try .parseIp4("127.0.0.1", 0);
    var server = try at.listen(io, .{});
    defer server.deinit(io);
    var found: std.ArrayList(struct { sockets.Table, sockets.Socket }) = .empty;
    defer found.deinit(testing.allocator);
    try sockets.scan(testing.allocator, io, std.os.linux.getpid(), &found);
    const port = server.socket.address.getPort();
    var hit = false;
    for (found.items) |x| {
        if (x[0] == .tcp and x[1].listening and x[1].local.port == port) hit = true;
    }
    try testing.expect(hit);
}
