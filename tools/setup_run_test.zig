// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of the run of `setup.zig` (03-installer ST-17): a failed step reported and the
//! rest run, the run failing with the list; a failed `check` stopping it.

const std = @import("std");
const Io = std.Io;
const setup = @import("setup.zig");
const step = @import("setup/step.zig");
const fake = @import("setup/fake.zig");

const testing = std.testing;
const runSteps = setup.runSteps;

const Probe = struct {
    var ran: [3]bool = @splat(false);
    fn settled(_: *step.Ctx) anyerror!bool {
        return true;
    }
    fn broken(_: *step.Ctx) anyerror!bool {
        return error.Broken;
    }
    fn mark(i: usize) *const fn (*step.Ctx) anyerror!bool {
        return switch (i) {
            0 => struct {
                fn f(_: *step.Ctx) anyerror!bool {
                    ran[0] = true;
                    return true;
                }
            }.f,
            1 => struct {
                fn f(_: *step.Ctx) anyerror!bool {
                    ran[1] = true;
                    return true;
                }
            }.f,
            else => struct {
                fn f(_: *step.Ctx) anyerror!bool {
                    ran[2] = true;
                    return true;
                }
            }.f,
        };
    }
    fn none(_: *step.Ctx) anyerror!void {}
};

test "ST-17: a failed step is reported, the rest run, the run fails with the list" {
    var t = try fake.Root.init();
    defer t.deinit();
    Probe.ran = @splat(false);
    const list = [_]step.Step{
        .{ .name = "security", .check = Probe.mark(0), .apply = Probe.none },
        .{ .name = "network", .check = Probe.broken, .apply = Probe.none },
        .{ .name = "ssh", .check = Probe.mark(1), .apply = Probe.none },
        .{ .name = "options", .check = Probe.broken, .apply = Probe.none },
        .{ .name = "examples", .check = Probe.mark(2), .apply = Probe.none },
    };
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try testing.expectError(error.StepsFailed, runSteps(&t.ctx, &list, &out.writer));
    try testing.expect(Probe.ran[0] and Probe.ran[1] and Probe.ran[2]);
    try testing.expectEqualStrings(
        \\zethro-setup: security: no change
        \\zethro-setup: network: FAIL Broken
        \\zethro-setup: ssh: no change
        \\zethro-setup: options: FAIL Broken
        \\zethro-setup: examples: no change
        \\zethro-setup: failed: network, options
        \\
    , out.written());
}

test "ST-17: a failed check stops the run" {
    var t = try fake.Root.init();
    defer t.deinit();
    Probe.ran = @splat(false);
    const list = [_]step.Step{
        .{ .name = "check", .check = Probe.broken, .apply = Probe.none },
        .{ .name = "apt", .check = Probe.mark(0), .apply = Probe.none },
    };
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try testing.expectError(error.StepsFailed, runSteps(&t.ctx, &list, &out.writer));
    try testing.expect(!Probe.ran[0]);
    try testing.expectEqualStrings(
        "zethro-setup: check: FAIL Broken\nzethro-setup: failed: check\n",
        out.written(),
    );
}

test "ST-17: a run without failure passes" {
    var t = try fake.Root.init();
    defer t.deinit();
    const list = [_]step.Step{.{ .name = "apt", .check = Probe.settled, .apply = Probe.none }};
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const s = try runSteps(&t.ctx, &list, &out.writer);
    try testing.expectEqual(@as(usize, 0), s.applied);
}
