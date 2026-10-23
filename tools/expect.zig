// SPDX-License-Identifier: BSD-2-Clause
//! Expectation files and the log matcher of the QEMU matrix (09-testing sec. 3).
//!
//! The format is the Zethro kernel project's (kernel 04-build-test sec. 7.2): `expect`,
//! `end`, `forbid`, `allow`, `timeout`, `screendump`; plus `ssh CHECK`. After `end` come
//! the phases in the order written: each `ssh` runs one fixed command over SSH and its
//! `expect` lines match that output (`doctor`, `stage`, `setup`, `greeter`, `session`;
//! 09-testing sec. 3); each `screendump NAME` saves the screen. Matching is a plain,
//! case-sensitive substring test: no pattern engine to attack or to get wrong (SC-02).
//!
//! Invariants: a parsed `Spec` holds printable ASCII only; every log byte outside 0x20 to
//! 0x7E is shown as `\xNN` before it is matched or reported (SC-04).

const std = @import("std");
const lines = @import("lines.zig");
const qmp = @import("qmp.zig");

/// The splitter of `lines.zig`, kept here for the runner.
pub const LineSplitter = lines.LineSplitter;

/// Limits of kernel 04-build-test sec. 7.2. The timeout ceiling is raised from 600 s to
/// 3600 s: an unattended install in the emulator takes the 15 minutes of R-INST-01, and
/// several times that without hardware acceleration.
pub const max_file_bytes = 64 * 1024;
pub const max_directives = 256;
pub const max_text = 200;
pub const max_timeout_s = 3600;
pub const default_timeout_s = 60;
/// An escaped line longer than this is cut and continues on the next line.
pub const max_line = lines.max_line;

/// The built-in forbids of 09-testing sec. 3, in `lines.zig`.
pub const builtin_forbids = lines.builtin_forbids;

const Directive = enum { expect, end, forbid, allow, timeout, ssh, screendump, sendkey };

/// The fixed commands an `ssh` directive may name (SC-02).
pub const Check = enum {
    doctor,
    stage,
    setup,
    greeter,
    session,
    locked,
    terminal,
    files,
    settings,
    light,
    /// 09-testing MX-04: the audit.
    lynis,
};

/// One step after the console phase: a command over SSH with its expectations, or a
/// screenshot by name (`a-z`, `0-9`, `-`, at most 32).
pub const Phase = union(enum) {
    ssh: struct { check: Check, expects: []const []const u8 },
    screendump: []const u8,
    /// Keys pressed together over QMP, as `qmp.validKeys` takes them.
    sendkey: []const u8,
};

pub const max_name = 32;

/// A parsed expectation file. Texts are slices of the source, which must outlive the Spec;
/// the lists are owned and freed by `deinit`.
pub const Spec = struct {
    /// Console expectations in order; when `ends`, the last one is the `end` text.
    console: []const []const u8,
    ends: bool,
    /// The phases after `end`, in order.
    phases: []const Phase,
    forbids: []const []const u8,
    allows: []const []const u8,
    timeout_s: u32,

    pub fn deinit(s: Spec, gpa: std.mem.Allocator) void {
        gpa.free(s.console);
        freePhases(gpa, s.phases);
        gpa.free(s.forbids);
        gpa.free(s.allows);
    }

    pub fn hasSsh(s: Spec) bool {
        for (s.phases) |p| if (p == .ssh) return true;
        return false;
    }
};

fn freePhases(gpa: std.mem.Allocator, phases: []const Phase) void {
    for (phases) |p| if (p == .ssh) gpa.free(p.ssh.expects);
    gpa.free(phases);
}

pub const ParseError = error{
    OutOfMemory,
    TooLarge,
    TooManyDirectives,
    UnknownDirective,
    BadText,
    BadTimeout,
    Misplaced,
    UnknownCheck,
    BadName,
};

/// Parses an expectation file. On error `line_no` holds the line at fault. Unknown
/// directives, non-printable text, `end` twice, `expect` after `end` outside an SSH phase,
/// `ssh` or `screendump` before `end`, an unknown check and a bad name are refused.
pub fn parse(gpa: std.mem.Allocator, text: []const u8, line_no: *usize) ParseError!Spec {
    line_no.* = 0;
    if (text.len > max_file_bytes) return error.TooLarge;
    var lists: [4]std.ArrayList([]const u8) = @splat(.empty);
    defer for (&lists) |*l| l.deinit(gpa);
    const console, const remote = .{ &lists[0], &lists[1] };
    const forbids, const allows = .{ &lists[2], &lists[3] };
    var phases: std.ArrayList(Phase) = .empty;
    errdefer phases.deinit(gpa);
    errdefer for (phases.items) |p| if (p == .ssh) gpa.free(p.ssh.expects);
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
            .ssh, .screendump, .sendkey => {
                if (!ends) return error.Misplaced;
                try close(gpa, &phases, check, remote);
                check = try open(gpa, &phases, directive, arg);
            },
        }
    }
    try close(gpa, &phases, check, remote);
    line_no.* = 0;
    return .{
        .console = try console.toOwnedSlice(gpa),
        .ends = ends,
        .phases = try phases.toOwnedSlice(gpa),
        .forbids = try forbids.toOwnedSlice(gpa),
        .allows = try allows.toOwnedSlice(gpa),
        .timeout_s = timeout_s,
    };
}

/// Ends the open SSH phase, if any, with the expectations gathered for it.
fn close(
    gpa: std.mem.Allocator,
    phases: *std.ArrayList(Phase),
    check: ?Check,
    remote: *std.ArrayList([]const u8),
) error{OutOfMemory}!void {
    const c = check orelse return;
    try phases.ensureUnusedCapacity(gpa, 1);
    const expects = try remote.toOwnedSlice(gpa);
    phases.appendAssumeCapacity(.{ .ssh = .{ .check = c, .expects = expects } });
}

/// Starts the phase of `directive`: an SSH phase returns its check, which gathers the
/// `expect` lines that follow; a screenshot or a key press is a phase of its own.
fn open(
    gpa: std.mem.Allocator,
    phases: *std.ArrayList(Phase),
    directive: Directive,
    arg: []const u8,
) ParseError!?Check {
    switch (directive) {
        .ssh => return std.meta.stringToEnum(Check, arg) orelse error.UnknownCheck,
        .sendkey => {
            if (!qmp.validKeys(arg)) return error.BadName;
            try phases.append(gpa, .{ .sendkey = arg });
        },
        else => {
            if (arg.len == 0 or arg.len > max_name) return error.BadName;
            for (arg) |c| if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and c != '-')
                return error.BadName;
            try phases.append(gpa, .{ .screendump = arg });
        },
    }
    return null;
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

/// The matcher of `lines.zig`.
pub const Matcher = lines.Matcher;

const testing = std.testing;

test {
    _ = lines;
}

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
    try expectParseError(error.BadName, 2, "end a\nsendkey meta_l-l-x-y\n");
    try expectParseError(error.Misplaced, 1, "sendkey ret\n");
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
        \\sendkey meta_l-l
        \\ssh doctor
        \\expect ok   R-BASE-03
        \\expect zethro-doctor:
    );
    defer s.deinit(testing.allocator);
    try testing.expect(s.hasSsh());
    try testing.expectEqual(@as(usize, 6), s.phases.len);
    try testing.expectEqualStrings("meta_l-l", s.phases[4].sendkey);
    try testing.expectEqual(Check.greeter, s.phases[0].ssh.check);
    try testing.expectEqualStrings("greeter: up", s.phases[0].ssh.expects[0]);
    try testing.expectEqualStrings("login", s.phases[1].screendump);
    try testing.expectEqual(Check.session, s.phases[2].ssh.check);
    try testing.expectEqualStrings("desktop-1", s.phases[3].screendump);
    try testing.expectEqual(@as(usize, 2), s.phases[5].ssh.expects.len);
}

test "matcher SSH phase uses its own expectations" {
    const s = try parseOk("end login:\nssh doctor\nexpect ok  R-SEC-05\n");
    defer s.deinit(testing.allocator);
    var m = Matcher.phase(&s, s.phases[0].ssh.expects);
    try testing.expect(m.feed("ok  R-SEC-05 listeners: ssh") == null);
    try testing.expect(m.done());
}

test "unlock is a console expectation that types the passphrase (09-testing sec. 3)" {
    const s = try parseOk(
        \\expect reboot: Restarting system
        \\unlock Please unlock disk
        \\expect zethro-setup: apt: applied
        \\unlock Please unlock disk
        \\end login:
    );
    defer s.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 5), s.console.len);
    try testing.expectEqualStrings("Please unlock disk", s.console[1]);
    try testing.expectEqualSlices(usize, &.{ 1, 3 }, s.unlocks);
    try testing.expect(s.hasUnlock());
    const plain = try parseOk("end login:\n");
    defer plain.deinit(testing.allocator);
    try testing.expect(!plain.hasUnlock());
    try expectParseError(error.Misplaced, 2, "end login:\nunlock Please unlock disk\n");
    try expectParseError(error.BadText, 1, "unlock\n");
}

test "unlocksDue: one passphrase for each unlock line met and not yet answered" {
    const unlocks = [_]usize{ 1, 3 };
    try testing.expectEqual(@as(usize, 0), unlocksDue(&unlocks, 1, 0));
    try testing.expectEqual(@as(usize, 1), unlocksDue(&unlocks, 2, 0));
    try testing.expectEqual(@as(usize, 0), unlocksDue(&unlocks, 3, 1));
    try testing.expectEqual(@as(usize, 1), unlocksDue(&unlocks, 4, 1));
    try testing.expectEqual(@as(usize, 2), unlocksDue(&unlocks, 5, 0));
    try testing.expectEqual(@as(usize, 0), unlocksDue(&unlocks, 5, 2));
}
