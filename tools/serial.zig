// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The serial console of a matrix cell (09-testing sec. 3), read from the emulator's
//! standard output through a pipe: the console phase acts on each line as it arrives, and
//! after it the rest of the console is copied to the cell's raw log until the emulator ends,
//! so the guest never waits on a full pipe.
//!
//! Invariants: a read waits at most the given time, so the caller keeps its deadline; the
//! descriptor is the caller's and is never closed here.

const std = @import("std");
const posix = std.posix;

/// What one wait on the console gave.
pub const Read = union(enum) {
    /// Bytes read into the buffer, at least one.
    data: usize,
    /// Nothing within the time given.
    timeout,
    /// The emulator closed its end.
    closed,
};

/// Waits up to `timeout_ms` for console bytes on `fd`, then reads what is there into `buf`.
pub fn readSome(fd: posix.fd_t, buf: []u8, timeout_ms: i32) !Read {
    var fds = [_]posix.pollfd{.{ .fd = fd, .events = posix.POLL.IN, .revents = 0 }};
    if (try posix.poll(&fds, timeout_ms) == 0) return .timeout;
    const n = try posix.read(fd, buf);
    return if (n == 0) .closed else .{ .data = n };
}

/// Copies the console from `fd` to `raw` until the emulator closes it or `stop` is set; then
/// what is there is copied and the descriptor is left open, for the second boot (MX-14).
pub fn drainUntil(fd: posix.fd_t, raw: *std.Io.Writer, stop: *std.atomic.Value(bool)) !void {
    var buf: [16 * 1024]u8 = undefined;
    while (true) {
        const told = stop.load(.acquire);
        switch (try readSome(fd, &buf, if (told) 0 else 100)) {
            .data => |n| try raw.writeAll(buf[0..n]),
            .closed => break,
            .timeout => if (told) break,
        }
    }
    try raw.flush();
}

/// Copies the console from `fd` to `raw` until the emulator closes it.
pub fn drain(fd: posix.fd_t, raw: *std.Io.Writer) !void {
    var buf: [16 * 1024]u8 = undefined;
    while (true) {
        const n = try posix.read(fd, &buf);
        if (n == 0) break;
        try raw.writeAll(buf[0..n]);
    }
    try raw.flush();
}

const testing = std.testing;
const linux = std.os.linux;

fn pipe() ![2]posix.fd_t {
    var fds: [2]i32 = undefined;
    if (linux.errno(linux.pipe2(&fds, .{ .CLOEXEC = true })) != .SUCCESS) return error.Pipe;
    return fds;
}

test "readSome: the bytes there, a timeout on silence, closed at the end" {
    const fds = try pipe();
    defer _ = linux.close(fds[0]);
    var buf: [16]u8 = undefined;
    try testing.expectEqual(Read.timeout, try readSome(fds[0], &buf, 10));
    _ = linux.write(fds[1], "login:\n", 7);
    try testing.expectEqual(Read{ .data = 7 }, try readSome(fds[0], &buf, 10));
    try testing.expectEqualStrings("login:\n", buf[0..7]);
    _ = linux.close(fds[1]);
    try testing.expectEqual(Read.closed, try readSome(fds[0], &buf, 10));
}

test "drainUntil: stops when told, and the descriptor stays open for the next phase" {
    const fds = try pipe();
    defer _ = linux.close(fds[0]);
    defer _ = linux.close(fds[1]);
    _ = linux.write(fds[1], "a\n", 2);
    var out: [16]u8 = undefined;
    var w: std.Io.Writer = .fixed(&out);
    var stop: std.atomic.Value(bool) = .init(true);
    // Told to stop before it starts: it copies what is there and returns.
    try drainUntil(fds[0], &w, &stop);
    try testing.expectEqualStrings("a\n", w.buffered());
    _ = linux.write(fds[1], "b", 1);
    var buf: [4]u8 = undefined;
    try testing.expectEqual(Read{ .data = 1 }, try readSome(fds[0], &buf, 10));
}

test "drain: everything up to the close, in order" {
    const fds = try pipe();
    defer _ = linux.close(fds[0]);
    _ = linux.write(fds[1], "a\nb\n", 4);
    _ = linux.write(fds[1], "c", 1);
    _ = linux.close(fds[1]);
    var out: [16]u8 = undefined;
    var w: std.Io.Writer = .fixed(&out);
    try drain(fds[0], &w);
    try testing.expectEqualStrings("a\nb\nc", w.buffered());
}
