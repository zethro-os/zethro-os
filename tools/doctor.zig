// SPDX-License-Identifier: BSD-2-Clause
//! `zethro-doctor` (09-testing sec. 5, R-BASE-06): runs the check of every runtime entry of
//! the coverage table on the running system and prints one line per result, then a summary.
//! Exit status 1 on any failure, 2 on warnings only, 3 when it cannot run.
//!
//! The doctor reads system state and writes nothing (07-security sec. 5); it runs as root,
//! since the loaded ruleset and sshd's effective configuration are root-only.
//!
//! Invariants: every runtime entry of the table has exactly one check and every check one
//! entry, asserted at compile time; checks run in table order.

const std = @import("std");
const Io = std.Io;
const step = @import("setup/step.zig");
const table = @import("doctor/table.zig");
const report = @import("doctor/report.zig");

pub const Check = *const fn (c: *step.Ctx, r: *report.Report) anyerror!void;

/// The check of each runtime entry, by requirement ID.
pub const checks = [_]struct { []const u8, Check }{};

/// The check of `id`, or null.
pub fn checkOf(id: []const u8) ?Check {
    _ = id;
    return null;
}

/// Runs every runtime check into `r`; a check that errors is a failure of its requirement.
pub fn runChecks(c: *step.Ctx, r: *report.Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

pub fn main(init: std.process.Init) !u8 {
    _ = init;
    return 3;
}

const testing = std.testing;
const fake = @import("setup/fake.zig");

test {
    _ = @import("doctor/report.zig");
    _ = @import("doctor/checks/base.zig");
    _ = @import("doctor/checks/network.zig");
    _ = @import("doctor/checks/shell.zig");
    _ = @import("doctor/checks/security.zig");
    _ = @import("setup/users.zig");
}

test "every runtime entry has its check; matrix and build entries have none" {
    var runtime: usize = 0;
    for (table.entries) |e| switch (e.kind) {
        .runtime => {
            runtime += 1;
            try testing.expect(checkOf(e.id) != null);
        },
        .matrix, .build => {
            try testing.expect(checkOf(e.id) == null);
            try testing.expect(e.note.len > 0);
        },
    };
    try testing.expectEqual(runtime, checks.len);
    try testing.expect(runtime >= 10);
}

test "an empty system fails; a check that errors becomes a failure line, not a crash" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("nproc", "2\n");
    var r: report.Report = .{ .arena = t.ctx.arena };
    try runChecks(&t.ctx, &r);
    try testing.expect(r.count(.fail) > 0);
    try testing.expectEqual(@as(u8, 1), r.exitStatus());
}
