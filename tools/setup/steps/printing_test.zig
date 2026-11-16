// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Test of printing off on the desktop (07 HD-21, H-52): the first boot's setup disables and
//! stops cups and cups-browsed; once the system is set up, printing is its user's to turn on.

const std = @import("std");
const printing = @import("printing.zig");
const fake = @import("../fake.zig");

const testing = std.testing;

test "HD-21: the first boot disables and stops cups.service, cups.socket and cups-browsed" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    for ([_][]const u8{ "cups.service", "cups.socket", "cups-browsed.service" }) |u| {
        var listed = false;
        for (printing.units) |p| listed = listed or std.mem.eql(u8, p, u);
        try testing.expect(listed);
    }
    for (printing.units) |u| {
        const ask = try std.fmt.allocPrint(t.ctx.arena, "systemctl is-enabled {s}", .{u});
        try t.fake.answer(ask, "enabled\n");
    }
    try testing.expect(!try printing.check(&t.ctx));
    try printing.apply(&t.ctx);
    for (printing.units) |u| {
        const want = try std.fmt.allocPrint(t.ctx.arena, "systemctl disable --now {s}", .{u});
        try testing.expect(t.fake.called(want));
    }
    // The service last: a socket or a path left active would start it again.
    const last = printing.units[printing.units.len - 1];
    try testing.expectEqualStrings("cups.service", last);
}

test "HD-21: disabled units pass; a set-up system and the server are left alone" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    try testing.expect(try printing.check(&t.ctx));
    try t.fake.answer("systemctl is-enabled cups.service", "enabled\n");
    try testing.expect(!try printing.check(&t.ctx));
    t.ctx.edition = .server;
    try testing.expect(try printing.check(&t.ctx));
    try printing.apply(&t.ctx);
    t.ctx.edition = .desktop;
    try t.write("var/lib/zethro/setup.done", "");
    try testing.expect(try printing.check(&t.ctx));
    try printing.apply(&t.ctx);
    try testing.expect(!t.fake.called("systemctl disable"));
}
