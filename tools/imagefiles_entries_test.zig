// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Tests of the boot entries and image files of D10.10 (03-installer IN-06, IN-18 to IN-20):
//! the custom screens entry, no other entry, the title's templates, the disk label. Kept
//! apart from `imagefiles_test.zig` so each file stays within STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const mod = @import("imagefiles.zig");
const Menu = mod.Menu;

const testing = std.testing;

fn render(comptime f: anytype, args: anytype) ![]u8 {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    errdefer out.deinit();
    try @call(.auto, f, .{&out.writer} ++ args);
    return out.toOwnedSlice();
}

const server_product: Menu = .{ .edition = .server, .testing = false, .version = "1.0" };
const desktop_product: Menu = .{ .edition = .desktop, .testing = false, .version = "1.0" };
const server_test: Menu = .{ .edition = .server, .testing = true, .version = "1.0" };
const none: []const []const u8 = &.{};

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

test "no entry of speech or rescue; Debian's word in no title (03 sec. 1, IN-19)" {
    const g = try render(mod.grubMenu, .{server_product});
    defer testing.allocator.free(g);
    try testing.expect(!has(g, "speakup") and !has(g, "--hotkey") and !has(g, "Rescue"));
    const m = try render(mod.isolinuxMenu, .{desktop_product});
    defer testing.allocator.free(m);
    try testing.expect(!has(m, "speakup") and !has(m, "^") and !has(m, "Rescue"));
    var lines = std.mem.splitScalar(u8, m, '\n');
    while (lines.next()) |l| if (std.mem.startsWith(u8, l, "    menu label "))
        try testing.expect(!has(l, "expert"));
}

test "test menus: the custom screens entry third, the custom entry with the screens preseed" {
    const g = try render(mod.grubMenu, .{server_test});
    defer testing.allocator.free(g);
    const screens = std.mem.indexOf(u8, g, "menuentry 'Install Zethro OS server, screens'").?;
    const custom = std.mem.indexOf(u8, g, "menuentry 'Install Zethro OS server, custom screens'").?;
    const product = std.mem.indexOf(u8, g, "menuentry 'Install Zethro OS server'").?;
    try testing.expect(screens < custom and custom < product);
    try testing.expect(has(g, "preseed/file=/cdrom/preseed/zethro-server-uefi-custom-screens" ++
        ".cfg zethro/custom=true"));
    const m = try render(mod.isolinuxMenu, .{server_test});
    defer testing.allocator.free(m);
    const third = "label entry2\n    menu label Install Zethro OS server, custom screens\n";
    try testing.expect(has(m, third));
    const p = try render(mod.grubMenu, .{server_product});
    defer testing.allocator.free(p);
    try testing.expect(!has(p, "custom screens"));
}

test "preseed: no preseed from DHCP, then the title's templates (03 IN-26, IN-19)" {
    const p = try render(mod.preseed, .{ "# common\n", .server, "uefi", none, none, null });
    defer testing.allocator.free(p);
    try testing.expect(has(p, "d-i preseed/early_command string " ++
        "echo 'dhcp_preseed_url() { :; }' >>/lib/preseed/preseed.sh && debconf-loadtemplate " ++
        "debian-installer /cdrom/preseed/title.templates && debconf-loadtemplate " ++
        "debian-installer /cdrom/preseed/country.templates\n"));
}

test "preseed of the custom screens: question 4 yes without a passphrase (09 MX-16)" {
    const t: mod.Test = .{
        .overlay = "# screens\n",
        .key = "ssh-ed25519 AAAA",
        .passphrase = null,
        .static = false,
        .custom = true,
    };
    const p = try render(mod.preseed, .{ "# common\n", .server, "uefi", none, none, t });
    defer testing.allocator.free(p);
    try testing.expect(has(p, "d-i zethro/encrypt boolean true\n"));
    try testing.expect(!has(p, "partman-crypto/passphrase"));
    // IN-14: no security option chosen, so the cell reaches partman's menu.
    try testing.expect(has(p, "d-i zethro/options multiselect\n"));
}

test "the driven preseed: question 4 kept, no passphrase, the audit of a custom entry (MX-20)" {
    const t: mod.Test = .{
        .overlay = "# test\n",
        .key = "ssh-ed25519 AAAA",
        .passphrase = "abcdefghijklmnopqrstuvwx",
        .static = false,
    };
    var driven = t;
    driven.driven = true;
    const d = try render(mod.preseed, .{ "# common\n", .server, "uefi", none, none, driven });
    defer testing.allocator.free(d);
    try testing.expect(has(d, "d-i zethro/encrypt boolean true\n"));
    try testing.expect(!has(d, "partman-crypto/passphrase"));
    // H-43: the mounts first; the audit judged by the cell's own lines, never stopping it.
    try testing.expect(has(d, " && grep ' /target' /proc/mounts >/dev/console && { "));
    try testing.expect(has(d, "custom >/dev/console 2>&1 || true; }"));
    try testing.expect(has(d, "/cdrom/preseed/zethro-server-uefi-custom.cfg " ++
        "/cdrom/preseed/zethro-server-uefi-custom-test.cfg custom >/dev/console"));
    const fresh = try render(mod.preseed, .{ "# common\n", .server, "uefi", none, none, t });
    defer testing.allocator.free(fresh);
    try testing.expect(has(fresh, "d-i partman-crypto/passphrase password"));
    try testing.expect(has(fresh, "zethro-server-uefi-test.cfg >/dev/console"));
}

test "diskInfo: Zethro OS, the version, the edition, amd64 (03 IN-20)" {
    const d = try render(mod.diskInfo, .{ "1.0.2", .desktop });
    defer testing.allocator.free(d);
    try testing.expectEqualStrings("Zethro OS 1.0.2 desktop amd64", d);
}

test "the late command ends with the note of the firmware's boot order (03 IN-23)" {
    const p = try render(mod.preseed, .{ "# common\n", .server, "uefi", none, none, null });
    defer testing.allocator.free(p);
    const late = std.mem.indexOf(u8, p, "sh /cdrom/preseed/late.sh").?;
    const note = std.mem.indexOf(u8, p, " && sh /cdrom/preseed/lastnote.sh").?;
    try testing.expect(late < note);
    try testing.expect(std.mem.indexOf(u8, p, "options.sh write").? < note);
}

test "pending list: one name per line" {
    const p = try render(mod.pendingList, .{&[_][]const u8{ "nmap", "tmux" }});
    defer testing.allocator.free(p);
    try testing.expect(std.mem.endsWith(u8, p, "nmap\ntmux\n"));
}

test "H-34: each image shows its own edition's two entries, one test per image" {
    for ([_]Menu{ server_product, desktop_product }) |menu| {
        const own = if (menu.edition == .server) "server" else "desktop";
        const other = if (menu.edition == .server) "desktop" else "server";
        const g = try render(mod.grubMenu, .{menu});
        defer testing.allocator.free(g);
        const m = try render(mod.isolinuxMenu, .{menu});
        defer testing.allocator.free(m);
        for ([_][]const u8{ g, m }) |text| try testing.expect(!has(text, other));
        const fmt = "Install Zethro OS {s}";
        const own_install = try std.fmt.allocPrint(testing.allocator, fmt, .{own});
        defer testing.allocator.free(own_install);
        try testing.expect(has(g, own_install) and has(m, own_install));
        try testing.expectEqual(@as(usize, 2), std.mem.count(u8, g, "menuentry "));
        try testing.expectEqual(@as(usize, 2), std.mem.count(u8, m, "label entry"));
    }
}

test "H-31 cell: the test menu's fourth entry, custom partitioning, driven by the cell" {
    const g = try render(mod.grubMenu, .{server_test});
    defer testing.allocator.free(g);
    const fourth = std.mem.indexOf(u8, g, "menuentry 'Install Zethro OS server, custom " ++
        "partitioning test'").?;
    const custom_screens = std.mem.indexOf(u8, g, "custom screens'").?;
    const product = std.mem.indexOf(u8, g, "menuentry 'Install Zethro OS server' {").?;
    try testing.expect(custom_screens < fourth and fourth < product);
    // The test entry's own preseed and the text frontend, with zethro/custom=true.
    try testing.expect(has(g, "preseed/file=/cdrom/preseed/zethro-server-uefi-custom-test.cfg " ++
        "zethro/custom=true "));
    try testing.expect(!has(g, "zethro/unattended"));
    const m = try render(mod.isolinuxMenu, .{server_test});
    defer testing.allocator.free(m);
    try testing.expect(has(m, "label entry3\n    menu label Install Zethro OS server, custom " ++
        "partitioning test\n"));
}

test "the language entry: graphical, its own preseed, on test images alone (IN-06, MX-21)" {
    const name = "Install Zethro OS server, language screens";
    const grub = try render(mod.grubMenu, .{server_test});
    defer testing.allocator.free(grub);
    const at = std.mem.indexOf(u8, grub, name).?;
    const entry = grub[at..std.mem.indexOfPos(u8, grub, at, "\n}").?];
    try testing.expect(has(entry, "preseed/file=/cdrom/preseed/zethro-server-uefi-language.cfg"));
    try testing.expect(has(entry, "/install.amd/gtk/initrd.gz"));
    try testing.expect(!has(entry, "DEBIAN_FRONTEND"));
    // Fifth: after the keep cells' entry, before the two of the edition (cells' `sendkey down`).
    const fourth = std.mem.indexOf(u8, grub, "custom partitioning test").?;
    try testing.expect(fourth < at);
    try testing.expect(at < std.mem.indexOf(u8, grub, "'Install Zethro OS server'").?);
    const product = try render(mod.grubMenu, .{server_product});
    defer testing.allocator.free(product);
    try testing.expect(!has(product, "language"));
}
