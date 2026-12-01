// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Tests of the `apt` step's Zethro packages (03-installer ST-19, D10.11): a package
//! `zethro-*` the lists name and the system lacks is installed from the `zethro` source, also
//! when Debian's mirrors do not answer. Kept apart from `apt.zig` (STANDARD CS-04).

const std = @import("std");
const apt = @import("apt.zig");
const fake = @import("../fake.zig");

const testing = std.testing;

test "zethroNames: the Zethro packages of the lists, on both editions" {
    var t = try fake.Root.init();
    defer t.deinit();
    for ([_]@TypeOf(t.ctx.edition){ .server, .desktop }) |ed| {
        t.ctx.edition = ed;
        const z = try apt.zethroNames(&t.ctx);
        var doc = false;
        for (z) |n| {
            try testing.expect(std.mem.startsWith(u8, n, "zethro-"));
            doc = doc or std.mem.eql(u8, n, "zethro-doc");
        }
        try testing.expect(doc);
    }
}

/// Every listed package installed, the Zethro ones but `missing`.
fn installedBut(t: *fake.Root, missing: []const u8) !void {
    var out: std.Io.Writer.Allocating = .init(t.ctx.arena);
    for (try apt.names(&t.ctx)) |n| try out.writer.print("{s} 1 installed\n", .{n});
    for (try apt.zethroNames(&t.ctx)) |n| {
        if (!std.mem.eql(u8, n, missing)) try out.writer.print("{s} 1 installed\n", .{n});
    }
    try t.fake.answer("dpkg-query", out.written());
}

test "ST-19: a listed Zethro package the system lacks, installed though Debian is offline" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installedBut(t, "zethro-doc");
    try t.fake.on("apt-get update", .{ .ok = false, .stdout = "", .stderr = "unreachable" });
    try testing.expect(!try apt.check(&t.ctx));
    try apt.apply(&t.ctx);
    var install: ?[]const u8 = null;
    for (t.fake.calls.items) |call| {
        if (std.mem.startsWith(u8, call, "apt-get install")) install = call;
    }
    try testing.expect(std.mem.endsWith(u8, install.?, " zethro-doc") or
        std.mem.indexOf(u8, install.?, " zethro-doc ") != null);
    try testing.expect(std.mem.indexOf(u8, install.?, " --no-remove ") != null);
    // Not left pending: the zethro source answered the updater.
    try testing.expect(try t.ctx.read(apt.pending) == null);
}

test "ST-19: every listed Zethro package installed, nothing to do for them" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installedBut(t, "");
    try t.fake.on("apt-get update", .{ .ok = true, .stdout = "", .stderr = "" });
    try apt.apply(&t.ctx);
    try testing.expect(!t.fake.called("apt-get install"));
}

test "selections: sysstat collects (07 HD-12)" {
    try testing.expectEqualStrings("etc/zethro/debconf-selections", apt.selections.path);
    const answer = "\nsysstat sysstat/enable boolean true\n";
    try testing.expect(std.mem.indexOf(u8, apt.selections.body, answer) != null);
}

test "names: the edition's lists and the firmware's boot loader, without zethro-*" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.firmware = .uefi;
    const n = try apt.names(&t.ctx);
    var has_shim = false;
    var has_fail2ban = false;
    for (n) |x| {
        try testing.expect(!std.mem.startsWith(u8, x, "zethro-"));
        try testing.expect(!std.mem.eql(u8, x, "grub-pc"));
        has_shim = has_shim or std.mem.eql(u8, x, "shim-signed");
        has_fail2ban = has_fail2ban or std.mem.eql(u8, x, "fail2ban");
    }
    try testing.expect(has_shim and has_fail2ban);
    t.ctx.edition = .desktop;
    t.ctx.firmware = .bios;
    for (try apt.names(&t.ctx)) |x| try testing.expect(!std.mem.eql(u8, x, "fail2ban"));
}

test "ST-20: no greeter started while apt installs; the guard gone afterwards" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("dpkg-query", "curl 1 installed\n");
    try t.fake.on("apt-get update", .{ .ok = true, .stdout = "", .stderr = "" });
    try apt.apply(&t.ctx);
    try testing.expect(try t.ctx.read(apt.policy_path) == null);
    const g = apt.policy_text;
    try testing.expect(std.mem.startsWith(u8, g, "#!/bin/sh\n"));
    try testing.expect(std.mem.indexOf(u8, g, "lightdm | display-manager) exit 101 ;;") != null);
    try testing.expect(std.mem.endsWith(u8, g, "exit 0\n"));
}

test "ST-20: a policy file already there is left as it is, and the guard is not written" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(apt.policy_path, "#!/bin/sh\nexit 101\n");
    try t.fake.answer("dpkg-query", "curl 1 installed\n");
    try t.fake.on("apt-get update", .{ .ok = true, .stdout = "", .stderr = "" });
    try apt.apply(&t.ctx);
    try testing.expectEqualStrings("#!/bin/sh\nexit 101\n", (try t.ctx.read(apt.policy_path)).?);
}

test "ST-20: the guard is removed also when apt fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("dpkg-query", "curl 1 installed\n");
    try t.fake.on("apt-get update", .{ .ok = true, .stdout = "", .stderr = "" });
    try t.fake.refuse("apt-get install", "E: broken");
    try testing.expectError(error.CommandFailed, apt.apply(&t.ctx));
    try testing.expect(try t.ctx.read(apt.policy_path) == null);
}
