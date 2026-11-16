// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Test of the doctor's printing line (R-SEC-12, 07 HD-21, H-52).

const std = @import("std");
const printing = @import("printing.zig");
const fake = @import("../../setup/fake.zig");
const Report = @import("../report.zig").Report;

const testing = std.testing;

fn run(t: *fake.Root) !Report {
    var r: Report = .{ .arena = t.ctx.arena };
    try printing.printing(&t.ctx, &r);
    return r;
}

fn aa(comptime status: []const u8) []const u8 {
    return "{\"profiles\": {\"/usr/sbin/cupsd\": \"enforce\"}, \"processes\": " ++
        "{\"/usr/sbin/cupsd\": [{\"profile\": \"/usr/sbin/cupsd\", \"pid\": \"812\", " ++
        "\"status\": \"" ++ status ++ "\"}]}}";
}

test "R-SEC-12: cupsd not running is printing off" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("systemctl is-active cups.service", "inactive\n");
    const r = try run(t);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqualStrings("R-SEC-12", r.lines.items[0].id);
    try testing.expectEqualStrings("printing off", r.lines.items[0].text);
}

test "R-SEC-12: cupsd running in its enforced profile is printing on" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("systemctl is-active cups.service", "active\n");
    try t.fake.answer("aa-status --json", aa("enforce"));
    const r = try run(t);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqualStrings("printing on, cupsd profile enforced", r.lines.items[0].text);
}

test "R-SEC-12: cupsd running unconfined, in complain or not listed fails" {
    const cases = [_][]const u8{
        aa("complain"),
        aa("unconfined"),
        "{\"profiles\": {\"/usr/sbin/cupsd\": \"enforce\"}, \"processes\": {}}",
        "not json",
    };
    for (cases) |json| {
        var t = try fake.Root.init();
        defer t.deinit();
        try t.fake.answer("systemctl is-active cups.service", "active\n");
        try t.fake.answer("aa-status --json", json);
        const r = try run(t);
        try testing.expectEqual(@as(usize, 1), r.count(.fail));
    }
}
