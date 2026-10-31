// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of the doctor's check of R-RT-01 (09-testing sec. 5), against a fake root that
//! holds the files of `/proc` and `/sys` the check reads.

const std = @import("std");
const core = @import("core.zig");
const Report = @import("../report.zig").Report;
const fake = @import("../../setup/fake.zig");

const testing = std.testing;

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

/// The state of Debian 13's kernel 6.12 as a Zethro server boots it (V, D10.1).
fn ready(t: *fake.Root) !void {
    try t.write("proc/mounts", "sysfs /sys sysfs rw,nosuid 0 0\n" ++
        "cgroup2 /sys/fs/cgroup cgroup2 rw,nosuid,nodev,noexec,relatime 0 0\n");
    try t.write("sys/fs/cgroup/cgroup.controllers", "cpuset cpu io memory hugetlb pids rdma\n");
    try t.write("sys/kernel/security/lsm", "lockdown,capability,landlock,yama,apparmor,bpf,ipe");
    try t.write("proc/sys/kernel/seccomp/actions_avail", "kill_process kill_thread trap errno " ++
        "user_notif trace log allow\n");
    try t.write("proc/sys/user/max_user_namespaces", "7645\n");
    try t.write("sys/kernel/btf/vmlinux", "\x9f\xeb\x01\x00");
    try t.write("sys/module/apparmor/parameters/enabled", "Y\n");
    try t.fake.answer("nft list table inet zethro", "table inet zethro {\n}\n");
    try t.fake.answer("bpftool version", "bpftool v7.5.0\nusing libbpf v1.5\n");
}

test "R-RT-01: every part the Core needs present gives one line" {
    var t = try fake.Root.init();
    defer t.deinit();
    try ready(t);
    var r = report(t);
    try core.core(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqual(@as(usize, 1), r.count(.ok));
    try testing.expectEqualStrings("R-RT-01", r.lines.items[0].id);
    try testing.expectEqualStrings("cgroups v2, Landlock, seccomp, user namespaces, nftables, " ++
        "bpftool, AppArmor", r.lines.items[0].text);
}

test "R-RT-01: each missing part fails by its name" {
    const Case = struct { path: []const u8, data: []const u8, named: []const u8 };
    const cases = [_]Case{
        .{
            .path = "proc/mounts",
            .data = "tmpfs /sys/fs/cgroup tmpfs rw 0 0\n",
            .named = "cgroups",
        },
        .{ .path = "sys/fs/cgroup/cgroup.controllers", .data = "cpu io pids\n", .named = "memory" },
        .{
            .path = "sys/kernel/security/lsm",
            .data = "lockdown,yama,apparmor",
            .named = "Landlock",
        },
        .{ .path = "proc/sys/kernel/seccomp/actions_avail", .data = "allow\n", .named = "seccomp" },
        .{ .path = "proc/sys/user/max_user_namespaces", .data = "0\n", .named = "namespaces" },
        .{ .path = "sys/module/apparmor/parameters/enabled", .data = "N\n", .named = "AppArmor" },
    };
    for (cases) |k| {
        var t = try fake.Root.init();
        defer t.deinit();
        try ready(t);
        try t.write(k.path, k.data);
        var r = report(t);
        try core.core(&t.ctx, &r);
        try testing.expectEqual(@as(usize, 1), r.count(.fail));
        try testing.expectEqual(@as(usize, 0), r.count(.ok));
        try testing.expect(std.mem.indexOf(u8, r.lines.items[0].text, k.named) != null);
    }
}

test "R-RT-01: no bpftool, no kernel types, no Zethro table each fail" {
    var t = try fake.Root.init();
    defer t.deinit();
    try ready(t);
    try t.fake.refuse("bpftool version", "bpftool: not found");
    try t.ctx.root.deleteFile(t.ctx.io, "sys/kernel/btf/vmlinux");
    try t.fake.refuse("nft list table inet zethro", "Error: No such file or directory");
    var r = report(t);
    try core.core(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 3), r.count(.fail));
}
