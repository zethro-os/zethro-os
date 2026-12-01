// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The doctor's check of R-SEC-10 (09-testing sec. 5; 07-security HD-04): the security options
//! `/etc/zethro/options` names, each as the step `options` leaves it (03-installer ST-16):
//! USBGuard's service running; auditd running with every key of the baseline loaded; under
//! the strict profile its rules in place, SSH masked and nothing listening on port 22.
//!
//! Invariants: the options file is parsed by allow-list (SC-02); fixed argument vectors only.

const std = @import("std");
const step = @import("../../setup/step.zig");
const choices = @import("../../setup/choices.zig");
const opt = @import("../../setup/steps/options.zig");
const Report = @import("../report.zig").Report;

const id = "R-SEC-10";

/// The line of R-INST-02 and R-NET-04 under the strict profile.
pub const ssh_off = "SSH off: the strict profile (R-SEC-10)";

/// True when the system chose the strict profile; a file outside the allow-list is not one.
pub fn strict(c: *step.Ctx) !bool {
    const set = choices.read(c) catch |err| switch (err) {
        error.BadOptions => return false,
        else => return err,
    };
    return set.contains(.strict);
}

pub fn options(c: *step.Ctx, r: *Report) !void {
    const set = choices.read(c) catch |err| switch (err) {
        error.BadOptions => return r.add(.fail, id, "/{s} outside 03-installer ST-16", .{
            choices.path,
        }),
        else => return err,
    };
    if (set.count() == 0) return r.add(.ok, id, "no option chosen (03-installer IN-14)", .{});
    if (set.contains(.usbguard)) {
        if (!try opt.usbguardSettled(c)) {
            try r.add(.fail, id, "usbguard.service is not enabled and active", .{});
        } else if (opt.usbBus(c)) {
            try r.add(.ok, id, "usbguard: its policy from the devices present, enforced", .{});
        } else try r.add(.ok, id, "usbguard: enabled; no USB bus, nothing to guard", .{});
    }
    if (set.contains(.auditd)) try auditd(c, r);
    if (set.contains(.strict)) try strictProfile(c, r);
}

fn auditd(c: *step.Ctx, r: *Report) !void {
    if (!try step.current(c, opt.audit_rules))
        return r.add(.fail, id, "/{s} differs from 07-security HD-15", .{opt.audit_rules.path});
    if (!try opt.running(c, "auditd.service"))
        return r.add(.fail, id, "auditd.service is not enabled and active", .{});
    if (!try opt.keysLoaded(c))
        return r.add(.fail, id, "auditd has not loaded every rule of HD-15", .{});
    try r.add(.ok, id, "auditd: the baseline rules of HD-15 loaded", .{});
}

fn strictProfile(c: *step.Ctx, r: *Report) !void {
    if (!try step.current(c, opt.strict_rules))
        return r.add(.fail, id, "/{s} differs from 07-security HD-16", .{opt.strict_rules.path});
    if (!try opt.sshMasked(c))
        return r.add(.fail, id, "strict: ssh.service and ssh.socket are not masked", .{});
    const out = try c.must(&.{ "ss", "-H", "-tln" });
    var lines = std.mem.splitScalar(u8, out.stdout, '\n');
    while (lines.next()) |line| {
        var f = std.mem.tokenizeAny(u8, line, " \t");
        for (0..3) |_| _ = f.next();
        const local = f.next() orelse continue;
        if (std.mem.endsWith(u8, local, ":22"))
            return r.add(.fail, id, "strict: {s} listens on port 22", .{local});
    }
    try r.add(.ok, id, "strict: SSH off, nothing out but the updates (HD-16)", .{});
}

test {
    _ = @import("options_test.zig");
}
