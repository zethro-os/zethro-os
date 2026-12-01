// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Part of step 6 `security` (07-security HD-21): printing off on the desktop until its user
//! turns it on. The first boot's setup disables and stops the units Debian enables; once the
//! system is set up (ST-08), a later run, as `zethro-update` makes, leaves the user's choice.

const std = @import("std");
const step = @import("../step.zig");

/// cups-browsed's when installed; triggers before the service, which they would start again.
pub const units = [_][]const u8{
    "cups-browsed.service", "cups.path", "cups.socket", "cups.service",
};
/// ST-08: the marker of a finished first boot, `setup.zig`'s.
const marker = "var/lib/zethro/setup.done";

fn enabled(c: *step.Ctx, unit: []const u8) !bool {
    const out = try c.run(&.{ "systemctl", "is-enabled", unit });
    return std.mem.eql(u8, std.mem.trimEnd(u8, out.stdout, "\n"), "enabled");
}

fn mine(c: *step.Ctx) !bool {
    return c.edition == .desktop and try c.read(marker) == null;
}

pub fn check(c: *step.Ctx) !bool {
    if (!try mine(c)) return true;
    for (units) |u| if (try enabled(c, u)) return false;
    return true;
}

pub fn apply(c: *step.Ctx) !void {
    if (!try mine(c)) return;
    for (units) |u| if (try enabled(c, u)) {
        _ = try c.must(&.{ "systemctl", "disable", "--now", u });
    };
}
