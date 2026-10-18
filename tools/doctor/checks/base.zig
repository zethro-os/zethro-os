// SPDX-License-Identifier: BSD-2-Clause
//! Doctor checks of the base (09-testing sec. 5): R-BASE-02, every listed package installed
//! (02-base PK-02, the listed part); R-INST-02, the stage files and SSH; R-INST-03, the marker
//! of a passed stage 2 (03-installer ST-08).

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;

pub fn packages(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

pub fn stage(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

pub fn marker(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

const testing = std.testing;
const fake = @import("../../setup/fake.zig");
const apt = @import("../../setup/steps/apt.zig");

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

test "packages: all listed installed, then one missing" {
    var t = try fake.Root.init();
    defer t.deinit();
    var out: std.Io.Writer.Allocating = .init(t.ctx.arena);
    for (try apt.names(&t.ctx)) |n| try out.writer.print("{s} 1 installed\n", .{n});
    try t.fake.answer("dpkg-query", out.written());
    var r = report(t);
    try packages(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try t.fake.answer("dpkg-query", "curl 1 installed\n");
    var f = report(t);
    try packages(&t.ctx, &f);
    try testing.expect(f.count(.fail) > 0);
}

test "stage: edition and stage files valid, SSH active; a bad edition fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write("etc/zethro/edition", "server\n");
    try t.write("etc/zethro/stage", "1\n");
    try t.fake.answer("systemctl is-active ssh.service", "active\n");
    var r = report(t);
    try stage(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try t.write("etc/zethro/edition", "laptop\n");
    var f = report(t);
    try stage(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
}

test "marker: present passes, absent fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    var f = report(t);
    try marker(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
    try t.write("var/lib/zethro/setup.done", "");
    var r = report(t);
    try marker(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.ok));
}
