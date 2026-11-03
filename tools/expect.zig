// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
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

const Directive = enum {
    expect,
    end,
    forbid,
    allow,
    timeout,
    ssh,
    screendump,
    sendkey,
    unlock,
    /// 09-testing MX-14: the guest reset, the second console phase.
    reboot,
    /// 09-testing MX-16: a wait for a screen silent on the serial line.
    sleep,
    /// 09-testing MX-20: a console phase without a reset, after keys chose an entry.
    follow,
};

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
    /// 09-testing MX-19: the owner's files and the firewall's, saved before an upgrade and
    /// verified after it.
    keepsave,
    keepverify,
    /// 09-testing MX-20: on the host, the disk read after the install.
    layout,
};

/// One step after the console phase: a command over SSH with its expectations, or a
/// screenshot by name (`a-z`, `0-9`, `-`, at most 32).
pub const Phase = union(enum) {
    ssh: struct { check: Check, expects: []const []const u8 },
    screendump: []const u8,
    /// Keys pressed together over QMP, as `qmp.validKeys` takes them.
    sendkey: []const u8,
    /// MX-14: the reset and the second boot's console, with that boot's allows.
    reboot: Boot,
    /// MX-16: seconds to wait, 1 to `max_sleep_s`.
    sleep: u16,
};

pub const max_sleep_s = 600;

/// The second boot of MX-14: its console expectations to its `end`, its unlock lines, and
/// the allows written after `reboot`, which replace the first boot's.
pub const Boot = struct {
    reset: bool = true, // false for `follow` (MX-20): the console goes on
    console: []const []const u8 = &.{},
    unlocks: []const usize = &.{},
    allows: []const []const u8 = &.{},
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
        for (s.phases) |p| if (p == .reboot and p.reboot.unlocks.len > 0) return true;
        return s.unlocks.len > 0;
    }

    /// Whether a phase runs `check`, or any SSH check when null.
    pub fn has(s: Spec, check: ?Check) bool {
        for (s.phases) |p| if (p == .ssh and (check == null or p.ssh.check == check.?)) return true;
        return false;
    }
};

fn freePhases(gpa: std.mem.Allocator, phases: []const Phase) void {
    for (phases) |p| switch (p) {
        .ssh => |s| gpa.free(s.expects),
        .reboot => |b| {
            gpa.free(b.console);
            gpa.free(b.unlocks);
            gpa.free(b.allows);
        },
        else => {},
    };
    gpa.free(phases);
}

/// The second boot being read: its index in the phases, its lists, whether its `end` came.
const Second = struct {
    index: usize,
    console: std.ArrayList([]const u8) = .empty,
    unlocks: std.ArrayList(usize) = .empty,
    allows: std.ArrayList([]const u8) = .empty,
    ended: bool = false,
    fn deinit(s: *Second, gpa: std.mem.Allocator) void {
        inline for (.{ &s.console, &s.unlocks, &s.allows }) |l| l.deinit(gpa);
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
    BadName,
    NestedInclude,
    BadSleep,
};

/// Parses an expectation file. On error `line_no` holds the line at fault. Unknown
/// directives, non-printable text, `end` twice, `expect` after `end` outside an SSH phase,
/// `ssh` or `screendump` before `end`, an unknown check and a bad name are refused.
pub fn parse(gpa: std.mem.Allocator, text: []const u8, line_no: *usize) ParseError!Spec {
    line_no.* = 0;
    if (text.len > max_file_bytes) return error.TooLarge;
    var p: Parser = .{ .gpa = gpa };
    defer p.deinit();
    errdefer p.freePhases();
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
        if (try p.secondBoot(directive, arg)) continue;
        try p.directive(directive, arg);
    }
    try close(gpa, &p.phases, p.check, &p.remote);
    if (p.second) |s| if (!s.ended) return error.Misplaced;
    try p.finishSecond();
    line_no.* = 0;
    return .{
        .unlocks = try p.unlocks.toOwnedSlice(gpa),
        .console = try p.console.toOwnedSlice(gpa),
        .ends = p.ends,
        .phases = try p.phases.toOwnedSlice(gpa),
        .forbids = try p.forbids.toOwnedSlice(gpa),
        .allows = try p.allows.toOwnedSlice(gpa),
        .timeout_s = p.timeout_s,
    };
}

/// The state of `parse` between lines.
const Parser = struct {
    gpa: std.mem.Allocator,
    console: std.ArrayList([]const u8) = .empty,
    remote: std.ArrayList([]const u8) = .empty,
    forbids: std.ArrayList([]const u8) = .empty,
    allows: std.ArrayList([]const u8) = .empty,
    phases: std.ArrayList(Phase) = .empty,
    unlocks: std.ArrayList(usize) = .empty,
    timeout_s: u32 = default_timeout_s,
    ends: bool = false,
    check: ?Check = null,
    second: ?Second = null,
    /// MX-20: one `follow` block, then one `reboot` (MX-14), each after an `end`.
    followed: bool = false,
    rebooted: bool = false,
    /// The allows of the block read last go to its phase, and the block is closed.
    fn finishSecond(p: *Parser) error{OutOfMemory}!void {
        const s = if (p.second) |*s| s else return;
        p.phases.items[s.index].reboot.allows = try s.allows.toOwnedSlice(p.gpa);
        s.deinit(p.gpa);
        p.second = null;
    }

    fn deinit(p: *Parser) void {
        for ([_]*std.ArrayList([]const u8){ &p.console, &p.remote, &p.forbids, &p.allows }) |l|
            l.deinit(p.gpa);
        p.unlocks.deinit(p.gpa);
        if (p.second) |*s| s.deinit(p.gpa);
    }

    /// On an error: the phases and what they own so far.
    fn freePhases(p: *Parser) void {
        for (p.phases.items) |ph| switch (ph) {
            .ssh => |s| p.gpa.free(s.expects),
            .reboot => |b| {
                p.gpa.free(b.console);
                p.gpa.free(b.unlocks);
            },
            else => {},
        };
        p.phases.deinit(p.gpa);
    }

    /// MX-14: the second boot's console, up to its `end`; true when the line was its.
    fn secondBoot(p: *Parser, d: Directive, arg: []const u8) ParseError!bool {
        const s = if (p.second) |*s| s else return false;
        if (s.ended) return false;
        switch (d) {
            .expect, .unlock, .end => {
                if (d == .unlock) try s.unlocks.append(p.gpa, s.console.items.len);
                try s.console.append(p.gpa, try checkText(arg));
                if (d == .end) {
                    s.ended = true;
                    const r = &p.phases.items[s.index].reboot;
                    r.console = try s.console.toOwnedSlice(p.gpa);
                    r.unlocks = try s.unlocks.toOwnedSlice(p.gpa);
                }
                return true;
            },
            .ssh, .screendump, .sendkey, .reboot, .sleep, .follow => return error.Misplaced,
            else => return false,
        }
    }

    fn directive(p: *Parser, d: Directive, arg: []const u8) ParseError!void {
        const gpa = p.gpa;
        switch (d) {
            .reboot, .follow => {
                if (!p.ends or p.rebooted) return error.Misplaced;
                if (d == .follow and (p.followed or p.second != null)) return error.Misplaced;
                try p.finishSecond();
                try close(gpa, &p.phases, p.check, &p.remote);
                p.check = null;
                try p.phases.append(gpa, .{ .reboot = .{ .reset = d == .reboot } });
                p.second = .{ .index = p.phases.items.len - 1 };
                if (d == .follow) p.followed = true else p.rebooted = true;
            },
            .expect => {
                if (p.ends and p.check == null) return error.Misplaced;
                const to = if (p.check != null) &p.remote else &p.console;
                try to.append(gpa, try checkText(arg));
            },
            .unlock, .end => {
                if (p.ends) return error.Misplaced;
                if (d == .unlock) try p.unlocks.append(gpa, p.console.items.len);
                try p.console.append(gpa, try checkText(arg));
                p.ends = d == .end;
            },
            .forbid => try p.forbids.append(gpa, try checkText(arg)),
            // MX-14: an allow holds for the boot it is written in.
            .allow => {
                const to = if (p.second) |*s| &s.allows else &p.allows;
                try to.append(gpa, try checkText(arg));
            },
            .timeout => p.timeout_s = try checkTimeout(arg),
            .ssh, .screendump, .sendkey, .sleep => {
                if (!p.ends) return error.Misplaced;
                try close(gpa, &p.phases, p.check, &p.remote);
                p.check = try open(gpa, &p.phases, d, arg);
            },
        }
    }
};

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
        .sleep => {
            const n = std.fmt.parseUnsigned(u16, arg, 10) catch return error.BadSleep;
            if (n == 0 or n > max_sleep_s) return error.BadSleep;
            try phases.append(gpa, .{ .sleep = n });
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

/// 09-testing sec. 3: `include NAME`, in `expect_include.zig`.
pub const expand = @import("expect_include.zig").expand;
pub const withVersion = @import("expect_include.zig").withVersion;

test {
    _ = @import("expect_test.zig");
}
