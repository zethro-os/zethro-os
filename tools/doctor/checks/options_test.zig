// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of the doctor's check of R-SEC-10 (09-testing sec. 5; 07-security HD-04) and of
//! the strict profile's effect on the SSH checks of R-INST-02 and R-NET-04.

const std = @import("std");
const step = @import("../../setup/step.zig");
const choices = @import("../../setup/choices.zig");
const opt_step = @import("../../setup/steps/options.zig");
const options = @import("options.zig");
const base = @import("base.zig");
const network = @import("network.zig");
const Report = @import("../report.zig").Report;
const fake = @import("../../setup/fake.zig");

const testing = std.testing;

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

/// Every option applied as the step `options` leaves the system.
fn applied(t: *fake.Root) !void {
    t.ctx.edition = .server;
    try t.write(choices.path, "usbguard\nauditd\nstrict\n");
    try t.write("sys/bus/usb/devices/usb1", "");
    try step.install(&t.ctx, opt_step.usbguard_dropin);
    try step.install(&t.ctx, opt_step.audit_rules);
    try step.install(&t.ctx, opt_step.strict_rules);
    try t.fake.answer("systemctl is-enabled usbguard.service", "enabled\n");
    try t.fake.answer("systemctl is-active usbguard.service", "active\n");
    try t.fake.answer("systemctl is-enabled auditd.service", "enabled\n");
    try t.fake.answer("systemctl is-active auditd.service", "active\n");
    var listed: std.Io.Writer.Allocating = .init(t.ctx.arena);
    for (opt_step.audit_keys) |k| try listed.writer.print("-w /etc/x -p wa -k {s}\n", .{k});
    try t.fake.answer("auditctl -l", listed.written());
    try t.fake.answer("systemctl is-enabled ssh.", "masked\n");
    try t.fake.answer("ss -H -tln", "LISTEN 0 4096 127.0.0.53%lo:53 0.0.0.0:*\n");
}

test "R-SEC-10 without an option: one line, nothing else read" {
    var t = try fake.Root.init();
    defer t.deinit();
    var r = report(t);
    try options.options(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.ok));
    try testing.expectEqualStrings("no option chosen (03-installer IN-14)", r.lines.items[0].text);
    try testing.expect(!t.fake.called("systemctl"));
}

test "R-SEC-10 with every option: a line for each, no failure" {
    var t = try fake.Root.init();
    defer t.deinit();
    try applied(t);
    var r = report(t);
    try options.options(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqual(@as(usize, 3), r.count(.ok));
    for (r.lines.items) |l| try testing.expectEqualStrings("R-SEC-10", l.id);
    try testing.expect(has(r.lines.items[0].text, "usbguard"));
    try testing.expect(has(r.lines.items[1].text, "auditd"));
    try testing.expect(has(r.lines.items[2].text, "strict"));
}

test "R-SEC-10 fails a stopped service, a missing key, SSH not masked or listening" {
    const Breaks = enum { usbguard, keys, masked, listener };
    for (std.enums.values(Breaks)) |b| {
        var t = try fake.Root.init();
        defer t.deinit();
        try applied(t);
        switch (b) {
            .usbguard => try t.fake.answer("systemctl is-active usbguard.service", "failed\n"),
            .keys => try t.fake.answer("auditctl -l", "No rules\n"),
            .masked => try t.fake.answer("systemctl is-enabled ssh.service", "enabled\n"),
            .listener => try t.fake.answer("ss -H -tln", "LISTEN 0 128 0.0.0.0:22 0.0.0.0:*\n"),
        }
        var r = report(t);
        try options.options(&t.ctx, &r);
        try testing.expectEqual(@as(usize, 1), r.count(.fail));
    }
}

test "R-SEC-10 without a USB bus: usbguard enabled with its drop-in is ok, without it fails" {
    for ([_]bool{ true, false }) |with_dropin| {
        var t = try fake.Root.init();
        defer t.deinit();
        t.ctx.edition = .server;
        try t.write(choices.path, "usbguard\n");
        if (with_dropin) try step.install(&t.ctx, opt_step.usbguard_dropin);
        try t.fake.answer("systemctl is-enabled usbguard.service", "enabled\n");
        try t.fake.answer("systemctl is-active usbguard.service", "inactive\n");
        var r = report(t);
        try options.options(&t.ctx, &r);
        try testing.expectEqual(@as(usize, @intFromBool(!with_dropin)), r.count(.fail));
        if (with_dropin) try testing.expect(has(r.lines.items[0].text, "no USB bus"));
    }
}

test "R-SEC-10 fails an options file outside the allow-list" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    try t.write(choices.path, "strict\n");
    var r = report(t);
    try options.options(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.fail));
}

test "under strict, R-INST-02 and R-NET-04 report SSH off instead of checking the server" {
    var t = try fake.Root.init();
    defer t.deinit();
    try applied(t);
    try t.write("etc/zethro/edition", "server\n");
    try t.write("etc/zethro/stage", "2\n");
    try t.fake.answer("systemctl is-active ssh.service", "inactive\n");
    var s = report(t);
    try base.stage(&t.ctx, &s);
    try testing.expectEqual(@as(usize, 0), s.count(.fail));
    try testing.expectEqualStrings("SSH off: the strict profile (R-SEC-10)", s.lines.items[2].text);
    try t.fake.refuse("sshd -T", "");
    var n = report(t);
    try network.ssh(&t.ctx, &n);
    try testing.expectEqual(@as(usize, 0), n.count(.fail));
    try testing.expectEqual(@as(usize, 1), n.lines.items.len);
    try testing.expectEqualStrings("SSH off: the strict profile (R-SEC-10)", n.lines.items[0].text);
    try testing.expect(!t.fake.called("fail2ban-client"));
}
