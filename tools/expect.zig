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
pub const lines = @import("lines.zig");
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

const Directive = enum { expect, end, forbid, allow, timeout, ssh, screendump, sendkey, unlock };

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
    /// 09-testing MX-09: the zethro repository from the runner's file server.
    repo,
    /// 09-testing MX-10: zethro-update, its undo, and the Zethro packages with the release.
    update,
    undo,
    versions,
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
    /// The indexes in `console` of the `unlock` lines, ascending: when one is met the
    /// runner types the cell's passphrase (09-testing sec. 3).
    unlocks: []const usize,
    ends: bool,
    /// The phases after `end`, in order.
    phases: []const Phase,
    forbids: []const []const u8,
    allows: []const []const u8,
    timeout_s: u32,

    pub fn deinit(s: Spec, gpa: std.mem.Allocator) void {
        gpa.free(s.console);
        gpa.free(s.unlocks);
        freePhases(gpa, s.phases);
        gpa.free(s.forbids);
        gpa.free(s.allows);
    }

    pub fn hasUnlock(s: Spec) bool {
        return s.unlocks.len > 0;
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
    var unlocks: std.ArrayList(usize) = .empty;
    defer unlocks.deinit(gpa);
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
            .unlock, .end => {
                if (ends) return error.Misplaced;
                if (directive == .unlock) try unlocks.append(gpa, console.items.len);
                try console.append(gpa, try checkText(arg));
                ends = directive == .end;
            },
            .forbid, .allow => try (if (directive == .forbid) forbids else allows)
                .append(gpa, try checkText(arg)),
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
        .unlocks = try unlocks.toOwnedSlice(gpa),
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

/// How many passphrases are due when `met` console expectations are met and `typed`
/// passphrases were typed: one for each unlock line among the met ones not yet answered.
pub fn unlocksDue(unlocks: []const usize, met: usize, typed: usize) usize {
    var due: usize = 0;
    for (unlocks[typed..]) |i| {
        if (i >= met) break;
        due += 1;
    }
    return due;
}

/// The matcher of `lines.zig`.
pub const Matcher = lines.Matcher;

test {
    _ = @import("expect_test.zig");
}
