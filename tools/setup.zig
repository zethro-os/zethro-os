// SPDX-License-Identifier: BSD-2-Clause
//! `zethro-setup`, stage 2 of 03-installer sec. 3 (D-05, R-INST-02 to R-INST-04): runs the
//! steps in the order of the chapter's table, each `apply` only where its `check` is false
//! (ST-01), reports one line per step on standard output for the console, and writes the
//! commands and their output to `/var/log/zethro-setup.log`. When every step passed, it
//! writes `/var/lib/zethro/setup.done`, which ends the first-boot unit's runs (ST-08).
//!
//! Options: `--edition server|desktop`, for a system without an edition file (ST-08). There
//! is no option that skips or weakens a step (ST-04).
//!
//! Invariants: a step's `check` is asked again after its `apply`, so a step that does not
//! settle stops the run instead of reporting success; the first failing step stops the run
//! and no marker is written.

const std = @import("std");
const Io = std.Io;
const step = @import("setup/step.zig");

pub const log_path = "var/log/zethro-setup.log";
pub const marker = "var/lib/zethro/setup.done";

/// The steps of 03 sec. 3 that D02.1 brings, in the chapter's order; `grub` follows `apt`
/// (ST-08), `ssh` is the SSH part of step 5.
pub const steps = [_]step.Step{
    @import("setup/steps/check.zig").step_def,
    @import("setup/steps/apt.zig").step_def,
    @import("setup/steps/grub.zig").step_def,
    @import("setup/steps/network.zig").step_def,
    @import("setup/steps/ssh.zig").step_def,
};

pub const Options = struct { edition: ?step.Edition = null };

/// Parses the arguments after the program name.
pub fn parseArgs(args: []const []const u8) !Options {
    _ = args;
    return error.NotImplemented;
}

/// What a run did.
pub const Summary = struct { applied: usize };

/// Runs `list` over `c`, one report line per step on `out`. Errors are the failing step's,
/// after its line was written.
pub fn runSteps(c: *step.Ctx, list: []const step.Step, out: *Io.Writer) !Summary {
    _ = c;
    _ = list;
    _ = out;
    return error.NotImplemented;
}

/// The last report line and the marker of a run that passed.
pub fn finish(c: *step.Ctx, s: Summary, out: *Io.Writer) !void {
    _ = c;
    _ = s;
    _ = out;
    return error.NotImplemented;
}

pub fn main(init: std.process.Init) !u8 {
    _ = init;
    return 1;
}

const testing = std.testing;
const fake = @import("setup/fake.zig");

test {
    _ = @import("setup/step.zig");
    _ = @import("setup/interfaces.zig");
    _ = @import("setup/steps/check.zig");
    _ = @import("setup/steps/apt.zig");
    _ = @import("setup/steps/grub.zig");
    _ = @import("setup/steps/network.zig");
    _ = @import("setup/steps/ssh.zig");
    _ = @import("poollock.zig");
}

test "parseArgs: no option, or one edition; nothing else" {
    try testing.expect((try parseArgs(&.{})).edition == null);
    const o = try parseArgs(&.{ "--edition", "server" });
    try testing.expectEqual(step.Edition.server, o.edition.?);
    try testing.expectError(error.BadValue, parseArgs(&.{ "--edition", "laptop" }));
    try testing.expectError(error.MissingValue, parseArgs(&.{"--edition"}));
    try testing.expectError(error.UnknownOption, parseArgs(&.{"--skip-security"}));
    const twice = [_][]const u8{ "--edition", "server", "--edition", "server" };
    try testing.expectError(error.Repeated, parseArgs(&twice));
}

var applied_flag = false;
fn alwaysDone(_: *step.Ctx) anyerror!bool {
    return true;
}
fn doneAfterApply(_: *step.Ctx) anyerror!bool {
    return applied_flag;
}
fn setFlag(_: *step.Ctx) anyerror!void {
    applied_flag = true;
}
fn never(_: *step.Ctx) anyerror!bool {
    return false;
}
fn nothing(_: *step.Ctx) anyerror!void {}
fn broken(_: *step.Ctx) anyerror!void {
    return error.Broken;
}

test "a finished system: every step reports no change, and so does the run" {
    var t = try fake.Root.init();
    defer t.deinit();
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const s = try runSteps(&t.ctx, &.{
        .{ .name = "one", .check = alwaysDone, .apply = nothing },
        .{ .name = "two", .check = alwaysDone, .apply = nothing },
    }, &out.writer);
    try finish(&t.ctx, s, &out.writer);
    try testing.expectEqualStrings(
        "zethro-setup: one: no change\nzethro-setup: two: no change\nzethro-setup: no change\n",
        out.written(),
    );
    try testing.expect(try t.ctx.read(marker) != null);
}

test "a step applies once and is checked again" {
    var t = try fake.Root.init();
    defer t.deinit();
    applied_flag = false;
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const one: step.Step = .{ .name = "one", .check = doneAfterApply, .apply = setFlag };
    const s = try runSteps(&t.ctx, &.{one}, &out.writer);
    try finish(&t.ctx, s, &out.writer);
    try testing.expectEqualStrings(
        "zethro-setup: one: applied\nzethro-setup: done, 1 step applied\n",
        out.written(),
    );
}

test "a step that does not settle, or fails, stops the run without the marker" {
    var t = try fake.Root.init();
    defer t.deinit();
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try testing.expectError(error.NotSettled, runSteps(&t.ctx, &.{
        .{ .name = "one", .check = never, .apply = nothing },
        .{ .name = "two", .check = alwaysDone, .apply = nothing },
    }, &out.writer));
    try testing.expectError(error.Broken, runSteps(&t.ctx, &.{
        .{ .name = "three", .check = never, .apply = broken },
    }, &out.writer));
    try testing.expectEqualStrings(
        "zethro-setup: one: FAIL NotSettled\nzethro-setup: three: FAIL Broken\n",
        out.written(),
    );
    try testing.expect(try t.ctx.read(marker) == null);
}
