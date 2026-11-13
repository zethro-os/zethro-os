// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Doctor checks of the installation and the boot (09-testing sec. 5, release 0.6):
//! R-INST-05, the device behind `/` proved LUKS2 through LVM, or a warning that root is plain;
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

/// `/` and the devices under it, from the file system up (`lsblk -s`): the first encrypted
/// device is the volume to prove, its container the row after it; none, and `/` is plain.
pub fn luks(c: *step.Ctx, r: *Report) !void {
    const root = try c.run(&.{ "findmnt", "-n", "-o", "SOURCE", "/" });
    const source = std.mem.trimEnd(u8, root.stdout, "\n");
    const chain = try c.run(&.{ "lsblk", "-n", "-s", "-r", "-o", "NAME,TYPE,UUID", source });
    var lines = std.mem.splitScalar(u8, chain.stdout, '\n');
    var volume: ?[]const u8 = null;
    while (lines.next()) |l| {
        var f = std.mem.splitScalar(u8, l, ' ');
        const name = f.next().?;
        const kind = f.next() orelse "";
        if (volume) |v| return proveVolume(c, r, v, f.next() orelse "");
        if (std.mem.eql(u8, kind, "crypt")) volume = name;
    }
    if (volume) |v| return r.add(.fail, "R-INST-05", "{s}: no device below it", .{v});
    try r.add(.warn, "R-INST-05", "root is not encrypted (question 4 answered no)", .{});
}

fn proveVolume(c: *step.Ctx, r: *Report, name: []const u8, uuid: []const u8) !void {
    if (!validUuid(uuid))
        return r.add(.fail, "R-INST-05", "{s}: container is not a UUID", .{name});
    const version = luksVersion(c, uuid) catch |err|
        return r.add(.fail, "R-INST-05", "{s}: header not readable: {t}", .{ name, err });
    if (version == 2) return r.add(.ok, "R-INST-05", "/ on LUKS2: {s}", .{name});
    try r.add(.fail, "R-INST-05", "{s}: not LUKS2 (version {d})", .{ name, version });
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

const lvm_over_crypt =
    "zethro-root lvm \nvda3_crypt crypt \nvda3 part " ++ test_uuid ++ "\nvda disk \n";
const lsblk = "lsblk -n -s -r -o NAME,TYPE,UUID";

test "R-INST-05: a plain root warns, never fails, whatever crypttab holds" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("findmnt -n -o SOURCE /", "/dev/mapper/zethro-root\n");
    try t.fake.answer(lsblk, "zethro-root lvm \nvda3 part \nvda disk \n");
    try t.write("etc/crypttab", "vda3_crypt UUID=" ++ test_uuid ++ " none luks\n");
    var r = report(t);
    try luks(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.warn));
    try testing.expectEqual(@as(usize, 0), r.count(.fail) + r.count(.ok));
}

test "R-INST-05: LUKS2 under / passes; LUKS1, a missing header, a bad UUID fail" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write("dev/disk/by-uuid/" ++ test_uuid, luks_magic ++ "\x00\x02" ++ "rest");
    try t.fake.answer("findmnt -n -o SOURCE /", "/dev/mapper/zethro-root\n");
    try t.fake.answer(lsblk, lvm_over_crypt);
    var r = report(t);
    try luks(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.ok));
    try testing.expectEqual(@as(usize, 0), r.count(.fail) + r.count(.warn));
    try t.write("dev/disk/by-uuid/" ++ test_uuid, luks_magic ++ "\x00\x01" ++ "rest");
    var r2 = report(t);
    try luks(&t.ctx, &r2);
    try testing.expectEqual(@as(usize, 1), r2.count(.fail));
    try t.fake.answer(lsblk, "r lvm \nc crypt \np part ../../etc/shadow\n");
    var r3 = report(t);
    try luks(&t.ctx, &r3);
    try testing.expectEqual(@as(usize, 1), r3.count(.fail));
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
