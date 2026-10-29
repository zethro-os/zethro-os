// SPDX-License-Identifier: BSD-2-Clause
//! Doctor checks of the installation and the boot (09-testing sec. 5, release 0.6):
//! R-INST-05, each volume of `/etc/crypttab` LUKS2 with `/` on one of them, or a plain disk;
//! R-DESK-06, the boot skins of 03-installer ST-15 in place on the desktop.
//!
//! Invariants: a volume's header is read for its first eight bytes only, through the
//! `/dev/disk/by-uuid/` link of a UUID that passed the allow-list (SC-02); nothing is written.

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;
const boot = @import("../../setup/steps/boot.zig");

/// LUKS's magic and the version that follows it (cryptsetup, `luks2.h`).
const luks_magic = "LUKS\xba\xbe";

/// A UUID as `blkid` writes it: hex digits and dashes.
fn validUuid(s: []const u8) bool {
    if (s.len == 0 or s.len > 64) return false;
    for (s) |c| if (!std.ascii.isHex(c) and c != '-') return false;
    return true;
}

/// The LUKS version of the volume `uuid`, 0 when it is no LUKS volume.
fn luksVersion(c: *step.Ctx, uuid: []const u8) !u16 {
    const path = try std.fmt.allocPrint(c.arena, "dev/disk/by-uuid/{s}", .{uuid});
    const f = try c.root.openFile(c.io, path, .{});
    defer f.close(c.io);
    var head: [8]u8 = undefined;
    if (try f.readPositionalAll(c.io, &head, 0) != head.len) return 0;
    if (!std.mem.eql(u8, head[0..6], luks_magic)) return 0;
    return std.mem.readInt(u16, head[6..8], .big);
}

pub fn luks(c: *step.Ctx, r: *Report) !void {
    const tab = try c.read("etc/crypttab") orelse "";
    var names: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, tab, '\n');
    while (it.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (line.len == 0 or line[0] == '#') continue;
        var f = std.mem.tokenizeAny(u8, line, " \t");
        const name = f.next().?;
        const source = f.next() orelse "";
        if (!std.mem.startsWith(u8, source, "UUID=") or !validUuid(source[5..])) {
            try r.add(.fail, "R-INST-05", "{s}: source is not a UUID", .{name});
            continue;
        }
        const version = luksVersion(c, source[5..]) catch |err| {
            try r.add(.fail, "R-INST-05", "{s}: header not readable: {t}", .{ name, err });
            continue;
        };
        if (version == 2) {
            try names.append(c.arena, name);
        } else try r.add(.fail, "R-INST-05", "{s}: not LUKS2 (version {d})", .{ name, version });
    }
    if (names.items.len == 0) {
        if (tab.len == 0 or std.mem.trim(u8, tab, " \t\n").len == 0 or onlyComments(tab))
            try r.add(.ok, "R-INST-05", "plain disk (question 4 answered no)", .{});
        return;
    }
    // `/` and the devices under it, from the file system up (`lsblk -s`).
    const root = try c.run(&.{ "findmnt", "-n", "-o", "SOURCE", "/" });
    const source = std.mem.trimEnd(u8, root.stdout, "\n");
    const chain = try c.run(&.{ "lsblk", "-n", "-s", "-r", "-o", "NAME,TYPE", source });
    var lines = std.mem.splitScalar(u8, chain.stdout, '\n');
    while (lines.next()) |l| {
        var f = std.mem.tokenizeScalar(u8, l, ' ');
        const name = f.next() orelse continue;
        if (!std.mem.eql(u8, f.next() orelse "", "crypt")) continue;
        for (names.items) |n| if (std.mem.eql(u8, n, name))
            return r.add(.ok, "R-INST-05", "/ on LUKS2: {s}", .{name});
    }
    try r.add(.fail, "R-INST-05", "/ is on none of the LUKS2 volumes of /etc/crypttab", .{});
}

fn onlyComments(tab: []const u8) bool {
    var it = std.mem.splitScalar(u8, tab, '\n');
    while (it.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (line.len != 0 and line[0] != '#') return false;
    }
    return true;
}

pub fn skins(c: *step.Ctx, r: *Report) !void {
    if (c.edition == .server)
        return r.add(.ok, "R-DESK-06", "not applicable on the server", .{});
    if (try step.current(c, boot.dropin)) {
        try r.add(.ok, "R-DESK-06", "GRUB drop-in: 3 s, the theme, splash", .{});
    } else try r.add(.fail, "R-DESK-06", "/{s} changed or missing", .{boot.dropin.path});
    var stale: usize = 0;
    for (boot.theme_files) |f| {
        const same = boot.themeCurrent(c, f) catch false;
        if (!same) {
            stale += 1;
            try r.add(.fail, "R-DESK-06", "/{s}/{s} differs from the package", .{
                boot.theme_target,
                f,
            });
        }
    }
    // 04 BT-02: GRUB's font, when the package carries it.
    if (boot.fontStale(c) catch true) {
        stale += 1;
        try r.add(.fail, "R-DESK-06", "/{s}/{s} differs from the package", .{
            boot.theme_target,
            boot.theme_font,
        });
    }
    if (stale == 0) try r.add(.ok, "R-DESK-06", "GRUB theme in /{s}", .{boot.theme_target});
    if (try boot.plymouthCurrent(c)) {
        try r.add(.ok, "R-DESK-06", "Plymouth theme zethro", .{});
    } else try r.add(.fail, "R-DESK-06", "default.plymouth is not the Zethro theme", .{});
}

const testing = std.testing;
const fake = @import("../../setup/fake.zig");

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

const test_uuid = "5f8b2c1e-0d3a-4b7e-9c11-2a6f4e8d9b01";

test "R-INST-05: a plain disk passes as plain" {
    var t = try fake.Root.init();
    defer t.deinit();
    var r = report(t);
    try luks(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.ok));
    try t.write("etc/crypttab", "# <target name> <source device> <key file> <options>\n");
    var r2 = report(t);
    try luks(&t.ctx, &r2);
    try testing.expectEqual(@as(usize, 1), r2.count(.ok));
}

test "R-INST-05: LUKS2 under / passes; LUKS1, a missing header, / elsewhere fail" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write("etc/crypttab", "vda3_crypt UUID=" ++ test_uuid ++ " none luks,discard\n");
    try t.write("dev/disk/by-uuid/" ++ test_uuid, luks_magic ++ "\x00\x02" ++ "rest");
    try t.fake.answer("findmnt -n -o SOURCE /", "/dev/mapper/zethro-root\n");
    try t.fake.answer(
        "lsblk -n -s -r -o NAME,TYPE",
        "zethro-root lvm\nvda3_crypt crypt\nvda3 part\nvda disk\n",
    );
    var r = report(t);
    try luks(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.ok));
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try t.fake.answer("lsblk -n -s -r -o NAME,TYPE", "zethro-root lvm\nvda3 part\nvda disk\n");
    var r2 = report(t);
    try luks(&t.ctx, &r2);
    try testing.expectEqual(@as(usize, 1), r2.count(.fail));
    try t.write("dev/disk/by-uuid/" ++ test_uuid, luks_magic ++ "\x00\x01" ++ "rest");
    var r3 = report(t);
    try luks(&t.ctx, &r3);
    try testing.expectEqual(@as(usize, 1), r3.count(.fail));
    try t.write("etc/crypttab", "x UUID=../../etc/shadow none luks\ny UUID=0abc-1 none luks\n");
    var r4 = report(t);
    try luks(&t.ctx, &r4);
    try testing.expectEqual(@as(usize, 2), r4.count(.fail));
}

test "R-DESK-06: not applicable on the server; on the desktop each skin read back" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    var r = report(t);
    try skins(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.ok));
    t.ctx.edition = .desktop;
    inline for (boot.theme_files) |f| {
        try t.write(boot.theme_source ++ "/" ++ f, f);
        try t.write(boot.theme_target ++ "/" ++ f, f);
    }
    try step.install(&t.ctx, boot.dropin);
    try t.fake.answer(
        "update-alternatives --query default.plymouth",
        "Value: " ++ boot.plymouth_theme ++ "\n",
    );
    var r2 = report(t);
    try skins(&t.ctx, &r2);
    try testing.expectEqual(@as(usize, 3), r2.count(.ok));
    try t.write(boot.theme_target ++ "/mark.png", "other");
    try t.fake.answer("update-alternatives --query default.plymouth", "Value: none\n");
    var r3 = report(t);
    try skins(&t.ctx, &r3);
    try testing.expectEqual(@as(usize, 2), r3.count(.fail));
}

test "R-DESK-06: GRUB's font read back when the package carries it (04 BT-02)" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    inline for (boot.theme_files) |f| {
        try t.write(boot.theme_source ++ "/" ++ f, f);
        try t.write(boot.theme_target ++ "/" ++ f, f);
    }
    try step.install(&t.ctx, boot.dropin);
    try t.fake.answer(
        "update-alternatives --query default.plymouth",
        "Value: " ++ boot.plymouth_theme ++ "\n",
    );
    try t.write(boot.theme_source ++ "/" ++ boot.theme_font, "PFF2");
    var r = report(t);
    try skins(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.fail));
    try t.write(boot.theme_target ++ "/" ++ boot.theme_font, "PFF2");
    var r2 = report(t);
    try skins(&t.ctx, &r2);
    try testing.expectEqual(@as(usize, 0), r2.count(.fail));
}
