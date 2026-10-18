// SPDX-License-Identifier: BSD-2-Clause
//! Expectation files and the log matcher of the QEMU matrix (09-testing sec. 3).
//!
//! The format is the Zethro kernel project's (kernel 04-build-test sec. 7.2): `expect`,
//! `end`, `forbid`, `allow`, `timeout`; plus `ssh CHECK`, which opens the second phase,
//! matched against the output of one fixed command run over SSH: `doctor` runs
//! `zethro-doctor`, `stage` reads the edition and stage files (09-testing sec. 2, until
//! D02.2), `setup` reads them and runs stage 2 again (D02.1). Matching is a plain,
//! case-sensitive substring test: no pattern engine to attack or to get wrong (SC-02).
//!
//! Invariants: a parsed `Spec` holds printable ASCII only; every log byte outside 0x20 to
//! 0x7E is shown as `\xNN` before it is matched or reported (SC-04).

const std = @import("std");

/// Limits of kernel 04-build-test sec. 7.2. The timeout ceiling is raised from 600 s to
/// 3600 s: an unattended install in the emulator takes the 15 minutes of R-INST-01, and
/// several times that without hardware acceleration.
pub const max_file_bytes = 64 * 1024;
pub const max_directives = 256;
pub const max_text = 200;
pub const max_timeout_s = 3600;
pub const default_timeout_s = 60;
/// An escaped line longer than this is cut and continues on the next line.
pub const max_line = 1024;

/// Built-in forbids of 09-testing sec. 3; a line containing an `allow` text is exempt.
pub const builtin_forbids = [_][]const u8{
    "error:", "failed", "Traceback", "segfault", "apparmor=\"DENIED\"",
};

const Directive = enum { expect, end, forbid, allow, timeout, ssh };

/// The fixed commands an `ssh` directive may name (SC-02).
pub const Check = enum { doctor, stage, setup };

/// A parsed expectation file. Texts are slices of the source, which must outlive the Spec;
/// the lists are owned and freed by `deinit`.
pub const Spec = struct {
    /// Console expectations in order; when `ends`, the last one is the `end` text.
    console: []const []const u8,
    ends: bool,
    /// The command of the SSH phase; null without an `ssh` directive.
    ssh: ?Check,
    /// Expectations of the SSH phase, in order.
    remote: []const []const u8,
    forbids: []const []const u8,
    allows: []const []const u8,
    timeout_s: u32,

    pub fn deinit(s: Spec, gpa: std.mem.Allocator) void {
        gpa.free(s.console);
        gpa.free(s.remote);
        gpa.free(s.forbids);
        gpa.free(s.allows);
    }
};

pub const ParseError = error{
    OutOfMemory,
    TooLarge,
    TooManyDirectives,
    UnknownDirective,
    BadText,
    BadTimeout,
    Misplaced,
    UnknownCheck,
};

/// Parses an expectation file. On error `line_no` holds the line at fault. Unknown
/// directives, non-printable text, `end` twice, `expect` after `end` outside the SSH phase,
/// `ssh` without a preceding `end` or twice, and an unknown check are refused.
pub fn parse(gpa: std.mem.Allocator, text: []const u8, line_no: *usize) ParseError!Spec {
    line_no.* = 0;
    if (text.len > max_file_bytes) return error.TooLarge;
    var lists: [4]std.ArrayList([]const u8) = @splat(.empty);
    defer for (&lists) |*l| l.deinit(gpa);
    const console, const remote = .{ &lists[0], &lists[1] };
    const forbids, const allows = .{ &lists[2], &lists[3] };
    var timeout_s: u32 = default_timeout_s;
    var ends = false;
    var check: ?Check = null;
    var count: usize = 0;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        line_no.* += 1;
        const line = std.mem.trim(u8, raw, " \t");
        if (line.len == 0 or line[0] == '#') continue;
        count += 1;
        if (count > max_directives) return error.TooManyDirectives;
        const sp = std.mem.indexOfScalar(u8, line, ' ') orelse line.len;
        const arg = std.mem.trim(u8, line[sp..], " \t");
        const directive = std.meta.stringToEnum(Directive, line[0..sp]) orelse
            return error.UnknownDirective;
        switch (directive) {
            .expect => {
                if (ends and check == null) return error.Misplaced;
                try (if (check != null) remote else console).append(gpa, try checkText(arg));
            },
            .end => {
                if (ends) return error.Misplaced;
                try console.append(gpa, try checkText(arg));
                ends = true;
            },
            .forbid => try forbids.append(gpa, try checkText(arg)),
            .allow => try allows.append(gpa, try checkText(arg)),
            .timeout => timeout_s = try checkTimeout(arg),
            .ssh => {
                if (!ends or check != null) return error.Misplaced;
                check = std.meta.stringToEnum(Check, arg) orelse return error.UnknownCheck;
            },
        }
    }
    line_no.* = 0;
    return .{
        .console = try console.toOwnedSlice(gpa),
        .ends = ends,
        .ssh = check,
        .remote = try remote.toOwnedSlice(gpa),
        .forbids = try forbids.toOwnedSlice(gpa),
        .allows = try allows.toOwnedSlice(gpa),
        .timeout_s = timeout_s,
    };
}

fn checkText(arg: []const u8) error{BadText}![]const u8 {
    if (arg.len == 0 or arg.len > max_text) return error.BadText;
    for (arg) |c| if (c < 0x20 or c > 0x7e) return error.BadText;
    return arg;
}

fn checkTimeout(arg: []const u8) error{BadTimeout}!u32 {
    const n = std.fmt.parseInt(u32, arg, 10) catch return error.BadTimeout;
    if (n == 0 or n > max_timeout_s) return error.BadTimeout;
    return n;
}

/// Ordered matching of one phase. Borrows the lists of a Spec.
pub const Matcher = struct {
    expects: []const []const u8,
    forbids: []const []const u8,
    allows: []const []const u8,
    next: usize = 0,

    pub fn console(s: *const Spec) Matcher {
        return .{ .expects = s.console, .forbids = s.forbids, .allows = s.allows };
    }

    pub fn remote(s: *const Spec) Matcher {
        return .{ .expects = s.remote, .forbids = s.forbids, .allows = s.allows };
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

fn contains(line: []const u8, text: []const u8) bool {
    return std.mem.indexOf(u8, line, text) != null;
}

const testing = std.testing;

/// Comptime text repetition for test inputs (the `**` operator is gone in Zig 0.17).
fn repeat(comptime s: []const u8, comptime n: usize) *const [s.len * n]u8 {
    const text = comptime blk: {
        @setEvalBranchQuota(n + 1000);
        var out: [s.len * n]u8 = undefined;
        for (0..n) |i| @memcpy(out[i * s.len ..][0..s.len], s);
        break :blk out;
    };
    return &text;
}

fn parseOk(text: []const u8) !Spec {
    var line_no: usize = 0;
    return parse(testing.allocator, text, &line_no);
}

fn expectParseError(want: ParseError, want_line: usize, text: []const u8) !void {
    var line_no: usize = 0;
    try testing.expectError(want, parse(testing.allocator, text, &line_no));
    try testing.expectEqual(want_line, line_no);
}

test "parse reads every directive in order" {
    const s = try parseOk(
        \\# comment
        \\timeout 300
        \\expect BdsDxe: loading Boot
        \\forbid Kernel panic
        \\allow failed to load optional
        \\
        \\end login:
        \\ssh doctor
        \\expect ok  R-NET-02
    );
    defer s.deinit(testing.allocator);
    try testing.expectEqual(@as(u32, 300), s.timeout_s);
    try testing.expect(s.ends);
    try testing.expectEqual(@as(usize, 2), s.console.len);
    try testing.expectEqualStrings("BdsDxe: loading Boot", s.console[0]);
    try testing.expectEqualStrings("login:", s.console[1]);
    try testing.expectEqual(@as(usize, 1), s.phases.len);
    try testing.expectEqual(Check.doctor, s.phases[0].ssh.check);
    try testing.expectEqualStrings("ok  R-NET-02", s.phases[0].ssh.expects[0]);
    try testing.expectEqualStrings("Kernel panic", s.forbids[0]);
    try testing.expectEqualStrings("failed to load optional", s.allows[0]);
}

test "parse defaults: 60 s, no end, no SSH phase" {
    const s = try parseOk("expect a\n");
    defer s.deinit(testing.allocator);
    try testing.expectEqual(@as(u32, default_timeout_s), s.timeout_s);
    try testing.expect(!s.ends);
    try testing.expect(!s.hasSsh());
    try testing.expectEqual(@as(usize, 0), s.phases.len);
}

test "parse refuses what the format does not allow" {
    try expectParseError(error.UnknownDirective, 2, "expect a\nexpects b\n");
    try expectParseError(error.BadText, 1, "expect \x1b[0m\n");
    try expectParseError(error.BadText, 1, "expect a\r\n");
    try expectParseError(error.BadText, 1, "forbid\n");
    try expectParseError(error.BadTimeout, 1, "timeout 0\n");
    try expectParseError(error.BadTimeout, 1, "timeout 3601\n");
    try expectParseError(error.BadTimeout, 1, "timeout ten\n");
    try expectParseError(error.Misplaced, 2, "end a\nend b\n");
    try expectParseError(error.Misplaced, 2, "end a\nexpect b\n");
    try expectParseError(error.Misplaced, 1, "ssh doctor\n");
    try expectParseError(error.Misplaced, 1, "screendump login\n");
    try expectParseError(error.Misplaced, 3, "end a\nscreendump x\nexpect b\n");
    try expectParseError(error.BadName, 2, "end a\nscreendump ../x\n");
    try expectParseError(error.BadName, 2, "end a\nscreendump Login\n");
    try expectParseError(error.BadName, 2, "end a\nscreendump\n");
    try expectParseError(error.BadName, 2, "end a\nscreendump " ++ repeat("a", 33) ++ "\n");
    try expectParseError(error.UnknownCheck, 2, "end a\nssh rm -rf /\n");
    try expectParseError(error.UnknownCheck, 2, "end a\nssh\n");
}

test "parse enforces the size limits" {
    const long = "expect " ++ repeat("x", max_text + 1);
    try expectParseError(error.BadText, 1, long);
    const many = repeat("allow a\n", max_directives + 1);
    try expectParseError(error.TooManyDirectives, max_directives + 1, many);
    var line_no: usize = 0;
    const huge = repeat("#", max_file_bytes + 1);
    try testing.expectError(error.TooLarge, parse(testing.allocator, huge, &line_no));
}

test "matcher takes expectations in order, one per line" {
    const s = try parseOk("expect one\nend two\n");
    defer s.deinit(testing.allocator);
    var m = Matcher.console(&s);
    try testing.expectEqualStrings("one", m.pending().?);
    try testing.expect(m.feed("two first") == null);
    try testing.expect(m.feed("one and two") == null);
    try testing.expect(!m.done());
    try testing.expect(m.feed("two") == null);
    try testing.expect(m.done());
    try testing.expect(m.pending() == null);
}

test "matcher applies built-in and file forbids, and allow exempts" {
    const s = try parseOk("forbid Kernel panic\nallow failed to start optional\nexpect x\n");
    defer s.deinit(testing.allocator);
    var m = Matcher.console(&s);
    try testing.expectEqualStrings("error:", m.feed("grub error: no such device").?);
    try testing.expectEqualStrings("Kernel panic", m.feed("Kernel panic - not syncing").?);
    try testing.expect(m.feed("unit failed to start optional thing") == null);
    try testing.expect(m.feed("Error: capitalised is not the built-in") == null);
}

test "parse reads the setup and stage checks" {
    const s = try parseOk("end login:\nssh setup\nexpect zethro-setup: no change\n");
    defer s.deinit(testing.allocator);
    try testing.expectEqual(Check.setup, s.phases[0].ssh.check);
    const t = try parseOk("end login:\nssh stage\nexpect server\n");
    defer t.deinit(testing.allocator);
    try testing.expectEqual(Check.stage, t.phases[0].ssh.check);
}

test "parse reads SSH phases and screenshots in the order written (09-testing sec. 3)" {
    const s = try parseOk(
        \\end login:
        \\ssh greeter
        \\expect greeter: up
        \\screendump login
        \\ssh session
        \\expect session: x11 tester
        \\screendump desktop-1
        \\ssh doctor
        \\expect ok   R-BASE-03
        \\expect zethro-doctor:
    );
    defer s.deinit(testing.allocator);
    try testing.expect(s.hasSsh());
    try testing.expectEqual(@as(usize, 5), s.phases.len);
    try testing.expectEqual(Check.greeter, s.phases[0].ssh.check);
    try testing.expectEqualStrings("greeter: up", s.phases[0].ssh.expects[0]);
    try testing.expectEqualStrings("login", s.phases[1].screendump);
    try testing.expectEqual(Check.session, s.phases[2].ssh.check);
    try testing.expectEqualStrings("desktop-1", s.phases[3].screendump);
    try testing.expectEqual(@as(usize, 2), s.phases[4].ssh.expects.len);
}

test "matcher SSH phase uses its own expectations" {
    const s = try parseOk("end login:\nssh doctor\nexpect ok  R-SEC-05\n");
    defer s.deinit(testing.allocator);
    var m = Matcher.phase(&s, s.phases[0].ssh.expects);
    try testing.expect(m.feed("ok  R-SEC-05 listeners: ssh") == null);
    try testing.expect(m.done());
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
