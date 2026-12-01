// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Test of the `hardening` step's masks (07 HD-18, H-48): apt's two timers are stopped and
//! disabled before the mask and their failed state is cleared, so a fresh install lists no
//! failed unit. Kept apart from `hardening.zig` (STANDARD CS-04).

const std = @import("std");
const hardening = @import("hardening.zig");
const fake = @import("../fake.zig");

const testing = std.testing;

fn callAt(t: *fake.Root, prefix: []const u8) ?usize {
    for (t.fake.calls.items, 0..) |c, i| if (std.mem.startsWith(u8, c, prefix)) return i;
    return null;
}

test "H-48: apt's timers stopped and disabled before the mask, their failed state cleared" {
    var t = try fake.Root.init();
    defer t.deinit();
    try hardening.stage1(t);
    try hardening.apply(&t.ctx);
    const reset = "systemctl reset-failed apt-daily.timer apt-daily-upgrade.timer " ++
        "apt-daily.service apt-daily-upgrade.service";
    inline for (.{ "apt-daily.timer", "apt-daily-upgrade.timer" }) |u| {
        const off = callAt(t, "systemctl disable --now " ++ u).?;
        const mask = callAt(t, "systemctl mask --now " ++ u).?;
        try testing.expect(off < mask);
        try testing.expect(mask < callAt(t, reset).?);
    }
}
