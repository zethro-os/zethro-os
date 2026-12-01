// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Doctor check R-SEC-12 (07-security HD-21): printing off, or cupsd running in its AppArmor
//! profile in enforce mode, the only brake on a hole of CUPS that Debian does not fix.

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;

pub fn printing(c: *step.Ctx, r: *Report) !void {
    const id = "R-SEC-12";
    const active = try c.run(&.{ "systemctl", "is-active", "cups.service" });
    if (!std.mem.eql(u8, std.mem.trimEnd(u8, active.stdout, "\n"), "active"))
        return r.add(.ok, id, "printing off", .{});
    const out = try c.run(&.{ "aa-status", "--json" });
    if (out.ok and enforced(c.arena, out.stdout))
        return r.add(.ok, id, "printing on, cupsd profile enforced", .{});
    try r.add(.fail, id, "cupsd runs without its AppArmor profile in enforce mode", .{});
}

/// True when `aa-status --json` lists cupsd's processes, each confined in enforce mode.
fn enforced(arena: std.mem.Allocator, json: []const u8) bool {
    const v = std.json.parseFromSliceLeaky(std.json.Value, arena, json, .{}) catch return false;
    if (v != .object) return false;
    const procs = v.object.get("processes") orelse return false;
    if (procs != .object) return false;
    const list = procs.object.get("/usr/sbin/cupsd") orelse return false;
    if (list != .array or list.array.items.len == 0) return false;
    for (list.array.items) |p| {
        if (p != .object) return false;
        const s = p.object.get("status") orelse return false;
        if (s != .string or !std.mem.eql(u8, s.string, "enforce")) return false;
    }
    return true;
}
