// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Doctor checks of the base (09-testing sec. 5): R-BASE-02, every listed package installed
//! (02-base PK-02, the listed part, with the packages of the chosen options, PK-06); R-INST-02,
//! the stage files and SSH, off under the strict profile of R-SEC-10; R-INST-03, the marker of
//! a passed stage 2 (03-installer ST-08).

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;
const apt = @import("../../setup/steps/apt.zig");
const options = @import("options.zig");

pub fn packages(c: *step.Ctx, r: *Report) !void {
    const want = try apt.names(c);
    const have = try apt.installedPackages(c);
    var missing: usize = 0;
    for (want) |n| if (!have.contains(n)) {
        missing += 1;
        try r.add(.fail, "R-BASE-02", "{s} is listed and not installed", .{n});
    };
    // 03 ST-19: Zethro's own listed packages too.
    const own = try apt.zethroNames(c);
    for (own) |n| if (!have.contains(n)) {
        missing += 1;
        try r.add(.fail, "R-BASE-02", "{s} is listed and not installed", .{n});
    };
    const all = want.len + own.len;
    if (missing == 0) try r.add(.ok, "R-BASE-02", "all {d} listed packages installed", .{all});
    // 03 ST-05: what stage 2 left for a run with the network.
    var it = std.mem.tokenizeScalar(u8, try c.read(apt.pending) orelse "", '\n');
    while (it.next()) |n| try r.add(.warn, "R-BASE-02", "pending: {s}", .{n});
}

pub fn stage(c: *step.Ctx, r: *Report) !void {
    const edition = std.mem.trimEnd(u8, try c.read("etc/zethro/edition") orelse "", "\n");
    if (std.meta.stringToEnum(step.Edition, edition) != null) {
        try r.add(.ok, "R-INST-02", "edition {s}", .{edition});
    } else try r.add(.fail, "R-INST-02", "edition file holds no edition", .{});
    const stage_text = std.mem.trimEnd(u8, try c.read("etc/zethro/stage") orelse "", "\n");
    if (std.mem.eql(u8, stage_text, "1") or std.mem.eql(u8, stage_text, "2")) {
        try r.add(.ok, "R-INST-02", "stage {s}", .{stage_text});
    } else try r.add(.fail, "R-INST-02", "stage file holds no stage", .{});
    if (try options.strict(c)) return r.add(.ok, "R-INST-02", options.ssh_off, .{});
    const ssh = try c.run(&.{ "systemctl", "is-active", "ssh.service" });
    if (std.mem.eql(u8, std.mem.trimEnd(u8, ssh.stdout, "\n"), "active")) {
        try r.add(.ok, "R-INST-02", "SSH running", .{});
    } else try r.add(.fail, "R-INST-02", "SSH not running", .{});
}

pub fn marker(c: *step.Ctx, r: *Report) !void {
    if (try c.read("var/lib/zethro/setup.done") != null) {
        try r.add(.ok, "R-INST-03", "stage 2 finished", .{});
    } else try r.add(.fail, "R-INST-03", "stage 2 has not finished (no setup.done)", .{});
}

const testing = std.testing;
const fake = @import("../../setup/fake.zig");

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

test "packages: all listed installed, then one missing" {
    var t = try fake.Root.init();
    defer t.deinit();
    var out: std.Io.Writer.Allocating = .init(t.ctx.arena);
    for (try apt.names(&t.ctx)) |n| try out.writer.print("{s} 1 installed\n", .{n});
    for (try apt.zethroNames(&t.ctx)) |n| try out.writer.print("{s} 1 installed\n", .{n});
    try t.fake.answer("dpkg-query", out.written());
    var r = report(t);
    try packages(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try t.fake.answer("dpkg-query", "curl 1 installed\n");
    var f = report(t);
    try packages(&t.ctx, &f);
    try testing.expect(f.count(.fail) > 0);
}

test "packages: a listed Zethro package missing fails; a pending one warns (D10.11)" {
    var t = try fake.Root.init();
    defer t.deinit();
    var out: std.Io.Writer.Allocating = .init(t.ctx.arena);
    for (try apt.names(&t.ctx)) |n| try out.writer.print("{s} 1 installed\n", .{n});
    for (try apt.zethroNames(&t.ctx)) |n| {
        if (!std.mem.eql(u8, n, "zethro-doc")) try out.writer.print("{s} 1 installed\n", .{n});
    }
    try t.fake.answer("dpkg-query", out.written());
    var r = report(t);
    try packages(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.fail));
    try testing.expect(r.has(.fail, "zethro-doc is listed and not installed"));
    // 03 ST-05: what stage 2 left for a run with the network, one warning each.
    try t.write(apt.pending, "nmap\nzethro-doc\n");
    var w = report(t);
    try packages(&t.ctx, &w);
    try testing.expectEqual(@as(usize, 2), w.count(.warn));
    try testing.expect(w.has(.warn, "pending: nmap"));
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
