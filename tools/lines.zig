// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The lines of the QEMU matrix (09-testing sec. 3): a byte stream from the console or from
//! SSH becomes lines with every byte outside printable ASCII shown as `\xNN` before it is
//! matched or reported (SC-04), and the ordered matching of one phase's expectations.

const std = @import("std");

/// An escaped line longer than this is cut and continues on the next line.
pub const max_line = 1024;

/// Splits a byte stream into escaped lines: LF ends a line, CR is dropped, every other
/// byte outside 0x20 to 0x7E becomes `\xNN`.
pub const LineSplitter = struct {
    buf: [max_line]u8 = undefined,
    len: usize = 0,

    /// Calls `sink.line(text)` for every completed line; `text` is valid during the call.
    pub fn feed(s: *LineSplitter, bytes: []const u8, sink: anytype) !void {
        const hex = "0123456789ABCDEF";
        for (bytes) |b| switch (b) {
            '\n' => try s.emit(sink),
            '\r' => {},
            0x20...0x7e => try s.put(&.{b}, sink),
            else => try s.put(&.{ '\\', 'x', hex[b >> 4], hex[b & 15] }, sink),
        };
    }

    /// Emits the partial last line, if any.
    pub fn finish(s: *LineSplitter, sink: anytype) !void {
        if (s.len > 0) try s.emit(sink);
    }

    /// Emits the partial line if it holds `text`: a prompt such as `login: ` ends without a
    /// line feed and would otherwise never complete. Returns whether it emitted.
    pub fn flushIfContains(s: *LineSplitter, text: []const u8, sink: anytype) !bool {
        if (s.len == 0 or !contains(s.buf[0..s.len], text)) return false;
        try s.emit(sink);
        return true;
    }

    fn put(s: *LineSplitter, bytes: []const u8, sink: anytype) !void {
        if (s.len + bytes.len > max_line) try s.emit(sink);
        @memcpy(s.buf[s.len..][0..bytes.len], bytes);
        s.len += bytes.len;
    }

    fn emit(s: *LineSplitter, sink: anytype) !void {
        try sink.line(s.buf[0..s.len]);
        s.len = 0;
    }
};

/// Built-in forbids of 09-testing sec. 3; a line containing an `allow` text is exempt.
pub const builtin_forbids = [_][]const u8{
    "error:", "failed", "Traceback", "segfault", "apparmor=\"DENIED\"",
};

/// Ordered matching of one phase. Borrows the lists of a Spec.
pub const Matcher = struct {
    expects: []const []const u8,
    forbids: []const []const u8,
    allows: []const []const u8,
    next: usize = 0,

    pub fn console(s: anytype) Matcher {
        return .{ .expects = s.console, .forbids = s.forbids, .allows = s.allows };
    }

    /// The matcher of one SSH phase.
    pub fn phase(s: anytype, expects: []const []const u8) Matcher {
        return .{ .expects = expects, .forbids = s.forbids, .allows = s.allows };
    }

    /// Matches one escaped line. Returns the forbid text the line breaks, or null. A line
    /// satisfies at most one expectation.
    pub fn feed(m: *Matcher, line: []const u8) ?[]const u8 {
        for (m.allows) |a| if (contains(line, a)) return m.advance(line);
        for (builtin_forbids) |f| if (contains(line, f)) return f;
        for (m.forbids) |f| if (contains(line, f)) return f;
        return m.advance(line);
    }

    fn advance(m: *Matcher, line: []const u8) ?[]const u8 {
        if (m.pending()) |want| {
            if (contains(line, want)) m.next += 1;
        }
        return null;
    }

    pub fn done(m: Matcher) bool {
        return m.next == m.expects.len;
    }

    /// The first unsatisfied expectation, for the report.
    pub fn pending(m: Matcher) ?[]const u8 {
        return if (m.done()) null else m.expects[m.next];
    }
};

fn contains(line: []const u8, text: []const u8) bool {
    return std.mem.indexOf(u8, line, text) != null;
}

const testing = std.testing;

/// Comptime text repetition for test inputs.
fn repeat(comptime s: []const u8, comptime n: usize) *const [s.len * n]u8 {
    const text = comptime blk: {
        @setEvalBranchQuota(n + 1000);
        var out: [s.len * n]u8 = undefined;
        for (0..n) |i| @memcpy(out[i * s.len ..][0..s.len], s);
        break :blk out;
    };
    return &text;
}

const Collect = struct {
    lines: std.ArrayList([]u8) = .empty,

    fn line(c: *Collect, text: []const u8) !void {
        try c.lines.append(testing.allocator, try testing.allocator.dupe(u8, text));
    }

    fn deinit(c: *Collect) void {
        for (c.lines.items) |l| testing.allocator.free(l);
        c.lines.deinit(testing.allocator);
    }
};

test "splitter drops CR, escapes control bytes, joins chunks" {
    var c: Collect = .{};
    defer c.deinit();
    var s: LineSplitter = .{};
    try s.feed("Boot\x1b[2J ok\r\nsec", &c);
    try s.feed("ond\n\xff", &c);
    try s.finish(&c);
    try testing.expectEqual(@as(usize, 3), c.lines.items.len);
    try testing.expectEqualStrings("Boot\\x1B[2J ok", c.lines.items[0]);
    try testing.expectEqualStrings("second", c.lines.items[1]);
    try testing.expectEqualStrings("\\xFF", c.lines.items[2]);
}

test "splitter cuts an over-long line" {
    var c: Collect = .{};
    defer c.deinit();
    var s: LineSplitter = .{};
    try s.feed(repeat("y", max_line + 3) ++ "\n", &c);
    try testing.expectEqual(@as(usize, 2), c.lines.items.len);
    try testing.expectEqual(@as(usize, max_line), c.lines.items[0].len);
    try testing.expectEqualStrings("yyy", c.lines.items[1]);
}

test "splitter emits a prompt without a newline when it holds the awaited text" {
    var c: Collect = .{};
    defer c.deinit();
    var s: LineSplitter = .{};
    try s.feed("Debian GNU/Linux 13 zethro ttyS0\n\nzethro login: ", &c);
    try testing.expectEqual(@as(usize, 2), c.lines.items.len);
    try testing.expect(!try s.flushIfContains("Password:", &c));
    try testing.expect(try s.flushIfContains("login:", &c));
    try testing.expectEqualStrings("zethro login: ", c.lines.items[2]);
    try testing.expect(!try s.flushIfContains("login:", &c));
}
