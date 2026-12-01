// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The connection log of a cell (09-testing MX-02): the emulator's sockets, from the socket
//! links of `/proc/<pid>/fd` and the tables of `/proc/net/tcp`, `tcp6`, `udp` and `udp6`, each
//! written once to the cell's sockets file; a socket whose local address is not loopback, or
//! whose remote address is neither loopback nor unspecified, fails the cell.
//!
//! Invariants: the tables are read, never written; an address is printed from its numbers, so
//! the file holds only what this module formats (SC-04).

const std = @import("std");
const Io = std.Io;

pub const Table = enum { tcp, tcp6, udp, udp6 };

pub const Address = struct {
    v4: ?[4]u8 = null,
    v6: ?[16]u8 = null,
    port: u16,

    pub fn loopback(a: Address) bool {
        if (a.v4) |b| return b[0] == 127;
        if (a.v6) |b| {
            const lo: [16]u8 = .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 };
            if (std.mem.eql(u8, &b, &lo)) return true;
            // An IPv4 loopback address mapped into IPv6.
            const mapped = [_]u8{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff };
            return std.mem.eql(u8, b[0..12], &mapped) and b[12] == 127;
        }
        return false;
    }

    pub fn unspecified(a: Address) bool {
        if (a.v4) |b| return std.mem.allEqual(u8, &b, 0);
        if (a.v6) |b| return std.mem.allEqual(u8, &b, 0);
        return false;
    }

    pub fn text(a: Address, buf: []u8) []const u8 {
        if (a.v4) |b| return std.fmt.bufPrint(buf, "{d}.{d}.{d}.{d}:{d}", .{
            b[0], b[1], b[2], b[3], a.port,
        }) catch "?";
        if (a.v6) |b| return std.fmt.bufPrint(buf, "[{x}]:{d}", .{ &b, a.port }) catch "?";
        return "?";
    }
};

pub const Socket = struct { local: Address, remote: Address, inode: u64, listening: bool };

/// `HEX:PORT` of a table: IPv4 as one word, IPv6 as four, each word in host order.
fn address(table: Table, field: []const u8) ?Address {
    const colon = std.mem.indexOfScalar(u8, field, ':') orelse return null;
    const port = std.fmt.parseInt(u16, field[colon + 1 ..], 16) catch return null;
    const hex = field[0..colon];
    switch (table) {
        .tcp, .udp => {
            if (hex.len != 8) return null;
            const word = std.fmt.parseInt(u32, hex, 16) catch return null;
            return .{ .v4 = std.mem.toBytes(std.mem.nativeToLittle(u32, word)), .port = port };
        },
        .tcp6, .udp6 => {
            if (hex.len != 32) return null;
            var out: [16]u8 = undefined;
            for (0..4) |i| {
                const word = std.fmt.parseInt(u32, hex[i * 8 ..][0..8], 16) catch return null;
                out[i * 4 ..][0..4].* = std.mem.toBytes(std.mem.nativeToLittle(u32, word));
            }
            return .{ .v6 = out, .port = port };
        },
    }
}

/// One line of a table, or null for the header or a line that does not parse.
pub fn parseLine(table: Table, text: []const u8) ?Socket {
    var f = std.mem.tokenizeScalar(u8, text, ' ');
    _ = f.next() orelse return null; // sl
    const local = address(table, f.next() orelse return null) orelse return null;
    const remote = address(table, f.next() orelse return null) orelse return null;
    const state = f.next() orelse return null;
    // The queues, the timers, the retransmits, the uid and the timeout.
    for (0..5) |_| _ = f.next() orelse return null;
    const inode = std.fmt.parseInt(u64, f.next() orelse return null, 10) catch return null;
    // 0A is TCP_LISTEN; a UDP socket bound without a peer is listening as well.
    const listening = std.mem.eql(u8, state, "0A") or
        ((table == .udp or table == .udp6) and remote.unspecified());
    return .{ .local = local, .remote = remote, .inode = inode, .listening = listening };
}

/// MX-02: loopback here; loopback, or nothing for a listening socket, there.
pub fn allowed(s: Socket) bool {
    if (!s.local.loopback()) return false;
    return s.remote.loopback() or (s.listening and s.remote.unspecified());
}

/// The inode of a `socket:[N]` link of `/proc/<pid>/fd`, or null for another link.
pub fn inodeOf(link: []const u8) ?u64 {
    if (!std.mem.startsWith(u8, link, "socket:[") or !std.mem.endsWith(u8, link, "]")) return null;
    return std.fmt.parseInt(u64, link[8 .. link.len - 1], 10) catch null;
}

/// One line of the sockets file.
pub fn line(w: *Io.Writer, table: Table, s: Socket) Io.Writer.Error!void {
    var a: [64]u8 = undefined;
    var b: [64]u8 = undefined;
    const state = if (s.listening) "listen" else "connected";
    try w.print("{t} {s} {s} {s}\n", .{ table, s.local.text(&a), s.remote.text(&b), state });
}

/// A file of `/proc`, read to its end: its size is given as 0, so it is read as a stream.
fn readProc(io: Io, gpa: std.mem.Allocator, path: []const u8) ![]u8 {
    const file = try Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    var buf: [4096]u8 = undefined;
    var reader = file.readerStreaming(io, &buf);
    return reader.interface.allocRemaining(gpa, .limited(1 << 24));
}

/// The emulator's sockets now: each socket inode of `/proc/<pid>/fd` found in a table.
pub fn scan(
    gpa: std.mem.Allocator,
    io: Io,
    pid: std.posix.pid_t,
    out: *std.ArrayList(struct { Table, Socket }),
) !void {
    var inodes: std.AutoHashMapUnmanaged(u64, void) = .empty;
    defer inodes.deinit(gpa);
    var path_buf: [64]u8 = undefined;
    const fd_path = try std.fmt.bufPrint(&path_buf, "/proc/{d}/fd", .{pid});
    var dir = Io.Dir.cwd().openDir(io, fd_path, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    while (try it.next(io)) |e| {
        var link_buf: [256]u8 = undefined;
        const n = dir.readLink(io, e.name, &link_buf) catch continue;
        if (inodeOf(link_buf[0..n])) |i| try inodes.put(gpa, i, {});
    }
    if (inodes.count() == 0) return;
    for ([_]Table{ .tcp, .tcp6, .udp, .udp6 }) |t| {
        var name_buf: [32]u8 = undefined;
        const name = try std.fmt.bufPrint(&name_buf, "/proc/{d}/net/{t}", .{ pid, t });
        const text = readProc(io, gpa, name) catch |err| switch (err) {
            error.FileNotFound => continue,
            else => return err,
        };
        defer gpa.free(text);
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |l| {
            const s = parseLine(t, l) orelse continue;
            if (inodes.contains(s.inode)) try out.append(gpa, .{ t, s });
        }
    }
}

/// What the watcher found: set once, read by the runner when the cell ends (MX-02).
pub const Verdict = struct {
    bad: std.atomic.Value(bool) = .init(false),
    first: [160]u8 = undefined,
    first_len: usize = 0,
};

/// Each second until `stop`: the emulator's sockets, each new one written to `w`, the first
/// not allowed kept in `v`.
pub fn watch(
    gpa: std.mem.Allocator,
    io: Io,
    pid: std.posix.pid_t,
    w: *Io.Writer,
    stop: *std.atomic.Value(bool),
    v: *Verdict,
) !void {
    var seen: std.AutoHashMapUnmanaged(u64, void) = .empty;
    defer seen.deinit(gpa);
    while (!stop.load(.acquire)) {
        var now: std.ArrayList(struct { Table, Socket }) = .empty;
        defer now.deinit(gpa);
        try scan(gpa, io, pid, &now);
        for (now.items) |x| {
            if ((try seen.getOrPut(gpa, x[1].inode)).found_existing) continue;
            try line(w, x[0], x[1]);
            if (!allowed(x[1]) and !v.bad.load(.acquire)) {
                var fw: Io.Writer = .fixed(&v.first);
                line(&fw, x[0], x[1]) catch {};
                v.first_len = fw.buffered().len;
                v.bad.store(true, .release);
            }
        }
        try w.flush();
        try io.sleep(.fromSeconds(1), .awake);
    }
}

test {
    _ = @import("sockets_test.zig");
}
