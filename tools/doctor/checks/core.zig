// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The doctor's check of R-RT-01 (09-testing sec. 5): what the Zethro Core needs of the
//! system, read from `/proc` and `/sys` and two commands: cgroups v2 with its controllers,
//! Landlock among the active security modules, seccomp filters, user namespaces, the Zethro
//! table of nftables, the eBPF tool with the kernel's types, and AppArmor. One line when all
//! are there; otherwise a failure for each part missing.
//!
//! Invariants: reads and runs nothing but the fixed paths and argument vectors below (SC-05).

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;
const readProc = @import("resources.zig").readProc;

const id = "R-RT-01";

/// A file of `/proc` or `/sys`, read to its end (their sizes are not their contents).
fn trimmed(c: *step.Ctx, path: []const u8) ![]const u8 {
    return std.mem.trim(u8, try readProc(c, path) orelse "", " \n");
}

fn exists(c: *step.Ctx, path: []const u8) !bool {
    _ = c.root.statFile(c.io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    return true;
}

fn word(list: []const u8, w: []const u8, seps: []const u8) bool {
    var it = std.mem.tokenizeAny(u8, list, seps);
    while (it.next()) |x| if (std.mem.eql(u8, x, w)) return true;
    return false;
}

/// cgroups v2 mounted at `/sys/fs/cgroup`, with the controllers a service manager needs.
fn cgroups(c: *step.Ctx, r: *Report) !bool {
    const mounts = try readProc(c, "proc/mounts") orelse "";
    var lines = std.mem.splitScalar(u8, mounts, '\n');
    const v2 = while (lines.next()) |l| {
        var f = std.mem.tokenizeScalar(u8, l, ' ');
        _ = f.next();
        const at = f.next() orelse continue;
        const kind = f.next() orelse continue;
        if (std.mem.eql(u8, at, "/sys/fs/cgroup") and std.mem.eql(u8, kind, "cgroup2")) break true;
    } else false;
    if (!v2) {
        try r.add(.fail, id, "cgroups v2 not mounted at /sys/fs/cgroup", .{});
        return false;
    }
    const controllers = try trimmed(c, "sys/fs/cgroup/cgroup.controllers");
    for ([_][]const u8{ "cpu", "memory", "io", "pids" }) |want| if (!word(controllers, want, " ")) {
        try r.add(.fail, id, "cgroups v2 without the {s} controller", .{want});
        return false;
    };
    return true;
}

pub fn core(c: *step.Ctx, r: *Report) !void {
    var ok = try cgroups(c, r);
    if (!word(try trimmed(c, "sys/kernel/security/lsm"), "landlock", ",")) {
        try r.add(.fail, id, "Landlock is not an active security module", .{});
        ok = false;
    }
    if (!word(try trimmed(c, "proc/sys/kernel/seccomp/actions_avail"), "kill_process", " ")) {
        try r.add(.fail, id, "seccomp filters cannot kill a process", .{});
        ok = false;
    }
    const ns_text = try trimmed(c, "proc/sys/user/max_user_namespaces");
    const ns = std.fmt.parseInt(u32, ns_text, 10) catch 0;
    if (ns == 0) {
        try r.add(.fail, id, "user namespaces are off", .{});
        ok = false;
    }
    if (!(try c.run(&.{ "nft", "list", "table", "inet", "zethro" })).ok) {
        try r.add(.fail, id, "the nftables table inet zethro is not loaded", .{});
        ok = false;
    }
    if (!(try c.run(&.{ "bpftool", "version" })).ok) {
        try r.add(.fail, id, "bpftool does not run", .{});
        ok = false;
    }
    // Several MiB of the kernel's types: present, not read.
    if (!try exists(c, "sys/kernel/btf/vmlinux")) {
        try r.add(.fail, id, "the kernel's types are missing (/sys/kernel/btf/vmlinux)", .{});
        ok = false;
    }
    if (!std.mem.eql(u8, try trimmed(c, "sys/module/apparmor/parameters/enabled"), "Y")) {
        try r.add(.fail, id, "AppArmor is not enabled", .{});
        ok = false;
    }
    if (ok) try r.add(.ok, id, "cgroups v2, Landlock, seccomp, user namespaces, nftables, " ++
        "bpftool, AppArmor", .{});
}

test {
    _ = @import("core_test.zig");
}
