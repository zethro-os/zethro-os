// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The sink of a cell's lines (09-testing sec. 3): the log, the last lines for the report,
//! and the matcher.
//!
//! Invariants: every line reaching the sink passed `expect.LineSplitter` (SC-04).

const std = @import("std");
const Io = std.Io;
const expect = @import("expect.zig");

const tail_lines = 40;

/// Receives escaped lines: logs them, keeps the last 40 for the report, matches them.
pub const Sink = struct {
    log: *Io.Writer,
    matcher: expect.Matcher,
    forbidden: ?[]const u8 = null,
    tail: Tail = .{},

    pub fn line(s: *Sink, text: []const u8) !void {
        try s.log.writeAll(text);
        try s.log.writeByte('\n');
        s.tail.push(text);
        if (s.forbidden == null) s.forbidden = s.matcher.feed(text);
    }
};

pub const Tail = struct {
    buf: [tail_lines][expect.max_line]u8 = undefined,
    len: [tail_lines]usize = @splat(0),
    next: usize = 0,
    count: usize = 0,

    pub fn push(t: *Tail, text: []const u8) void {
        @memcpy(t.buf[t.next][0..text.len], text);
        t.len[t.next] = text.len;
        t.next = (t.next + 1) % tail_lines;
        t.count = @min(t.count + 1, tail_lines);
    }

    pub fn write(t: *const Tail, w: *Io.Writer) !void {
        for (0..t.count) |k| {
            const i = (t.next + tail_lines - t.count + k) % tail_lines;
            try w.print("    {s}\n", .{t.buf[i][0..t.len[i]]});
        }
    }
};
