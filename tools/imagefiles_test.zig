// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `imagefiles.zig` (03-installer sec. 1 and 2), kept
//! apart so each file stays within STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const mod = @import("imagefiles.zig");
const Menu = mod.Menu;
const Test = mod.Test;
const base = mod.base;
const grubMenu = mod.grubMenu;
const initrd = mod.initrd;
const isolinuxMenu = mod.isolinuxMenu;
const pendingList = mod.pendingList;
const pkglist = mod.pkglist;
const poolName = mod.poolName;
const preseed = mod.preseed;
const select = mod.select;
const sources = mod.sources;
const title = mod.title;

const testing = std.testing;

fn render(comptime f: anytype, args: anytype) ![]u8 {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    errdefer out.deinit();
    try @call(.auto, f, .{&out.writer} ++ args);
    return out.toOwnedSlice();
}

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

test "poolName reads the package name of a pool path" {
    try testing.expectEqualStrings("curl", poolName("/pool/main/c/curl/curl_8.14.1-2_amd64.deb").?);
    try testing.expectEqualStrings("g++", poolName("/pool/main/g/gcc/g++_14.2.0-19_amd64.deb").?);
    try testing.expect(poolName("/pool/main/c/curl/curl_8.14.1-2_amd64.udeb") == null);
    try testing.expect(poolName("/pool/main/c/curl/Curl;rm_1_amd64.deb") == null);
    try testing.expect(poolName("/pool/main/c/curl/README") == null);
}

test "select splits by the pool and skips this repository's packages" {
    var n: usize = 0;
    const list = try pkglist.parse(testing.allocator,
        \\curl  # R-NET-02
        \\nmap  # R-NET-02
        \\zethro-setup  # R-INST-02
    , &n);
    defer list.deinit(testing.allocator);
    var pool: std.StringHashMapUnmanaged(void) = .empty;
    defer pool.deinit(testing.allocator);
    try pool.put(testing.allocator, "curl", {});
    try pool.put(testing.allocator, "zethro-setup", {});
    const s = try select(testing.allocator, &.{list}, &pool);
    defer s.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 1), s.install.len);
    try testing.expectEqualStrings("curl", s.install[0]);
    try testing.expectEqual(@as(usize, 1), s.pending.len);
    try testing.expectEqualStrings("nmap", s.pending[0]);
}

test "preseed: shared part, package include, late command with question 6; no test content" {
    const p = try render(
        preseed,
        .{
            "d-i passwd/root-login boolean false\n",
            .server,
            "uefi",
            &[_][]const u8{ "curl", "nano" },
            &[_][]const u8{ "grub-efi-amd64-signed", "shim-signed" },
            null,
        },
    );
    defer testing.allocator.free(p);
    try testing.expect(std.mem.startsWith(u8, p, "d-i passwd/root-login boolean false\n"));
    // PK-05: the firmware's boot loader follows the edition's packages.
    try testing.expect(
        has(p, "d-i pkgsel/include string curl nano grub-efi-amd64-signed shim-signed\n"),
    );
    // IN-08, IN-14: question 4, then the security options of the edition, at partitioning.
    try testing.expect(has(p, "d-i partman/early_command string sh /cdrom/preseed/encrypt.sh" ++
        " && sh /cdrom/preseed/options.sh ask server\n"));
    // IN-09: question 6 follows late.sh in the product's own late command; IN-14: the
    // options file after it.
    try testing.expect(has(p, "d-i preseed/late_command string sh /cdrom/preseed/late.sh server" ++
        " && sh /cdrom/preseed/sshkey.sh write && sh /cdrom/preseed/options.sh write\n"));
    try testing.expect(!has(p, "zethro/options"));
    try testing.expect(!has(p, "zethro/encrypt"));
    try testing.expect(!has(p, "zethro-di questions"));
    try testing.expect(!has(p, "sudoers"));
}

const test_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDspKOONs+2wA4/zM2kCj+iNgQApNJvbj0TabkYIx2qO";

test "preseed of an encrypted test image: question 4 with its passphrase, question 6, the audit" {
    const p = try render(
        preseed,
        .{
            "",
            .server,
            "uefi",
            &[_][]const u8{"curl"},
            &[_][]const u8{"grub-efi-amd64-signed"},
            Test{
                .overlay = "d-i passwd/username string tester\n",
                .key = test_key,
                .passphrase = "0123456789abcdef0123456789abcdef",
            },
        },
    );
    defer testing.allocator.free(p);
    try testing.expect(has(p, "d-i passwd/username string tester\n"));
    try testing.expect(has(p, "d-i zethro/encrypt boolean true\n"));
    try testing.expect(has(p, "d-i partman-crypto/passphrase password " ++
        "0123456789abcdef0123456789abcdef\n"));
    try testing.expect(has(p, "d-i partman-crypto/passphrase-again password " ++
        "0123456789abcdef0123456789abcdef\n"));
    // IN-06, IN-09: the test key is the answer of question 6, not a file copied in place.
    try testing.expect(has(p, "d-i zethro/ssh-key string " ++ test_key ++ "\n"));
    try testing.expect(!has(p, "test_key.pub"));
    try testing.expect(has(p, "late_command string sh /cdrom/preseed/late.sh server" ++
        " && sh /cdrom/preseed/sshkey.sh write && sh /cdrom/preseed/options.sh write && "));
    // IN-14: only the options variant answers the options question.
    try testing.expect(!has(p, "zethro/options"));
    try testing.expect(!has(p, "zethro-test-doctor"));
    // IN-06: the test user may run zethro-setup alone; the file is checked by visudo.
    try testing.expect(has(p, " && cp /cdrom/zethro/90-zethro-test /target/etc/sudoers.d/"));
    try testing.expect(has(p, " && in-target visudo -cf /etc/sudoers.d/90-zethro-test"));
    // 09-testing MX-09: the zethro source names the runner's file server, after late.sh.
    try testing.expect(has(p, " && cp /cdrom/zethro/zethro-test.sources" ++
        " /target/etc/apt/sources.list.d/zethro.sources"));
    // IN-10: the audit is the last command, on the product and the test preseed of the image.
    try testing.expect(std.mem.endsWith(u8, p, " && /tmp/zethro-di questions /var/log/syslog" ++
        " /cdrom/preseed/zethro-server-uefi.cfg /cdrom/preseed/zethro-server-uefi-test.cfg" ++
        " >/dev/console 2>&1\n"));
    try testing.expect(!has(p, "lightdm"));
}

test "preseed of a plain test image: question 4 no, no passphrase; desktop autologin" {
    const p = try render(
        preseed,
        .{
            "",
            .desktop,
            "bios",
            &[_][]const u8{"curl"},
            &[_][]const u8{"grub-pc"},
            Test{ .overlay = "x\n", .key = test_key, .passphrase = null },
        },
    );
    defer testing.allocator.free(p);
    try testing.expect(has(p, "d-i zethro/encrypt boolean false\n"));
    try testing.expect(!has(p, "partman-crypto/passphrase"));
    // IN-06: on the desktop test image the test user logs in after the greeter has shown.
    try testing.expect(has(p, " && mkdir -p /target/etc/lightdm/lightdm.conf.d" ++
        " && cp /cdrom/zethro/90-zethro-test.conf /target/etc/lightdm/lightdm.conf.d/"));
    try testing.expect(has(p, " /cdrom/preseed/zethro-desktop-bios-test.cfg >/dev/console"));
    try testing.expect(!has(p, "netcfg/"));
}

test "preseed of a static test image: the installer's network questions, 09-testing MX-08" {
    const t: Test = .{ .overlay = "x\n", .key = test_key, .passphrase = null, .static = true };
    const p = try render(preseed, .{ "", .desktop, "bios", &[_][]const u8{}, &[_][]const u8{}, t });
    defer testing.allocator.free(p);
    const want = "d-i netcfg/disable_autoconfig boolean true\n" ++
        "d-i netcfg/get_ipaddress string 10.0.2.20\n" ++
        "d-i netcfg/get_netmask string 255.255.255.0\n" ++
        "d-i netcfg/get_gateway string 10.0.2.2\n" ++
        "d-i netcfg/get_nameservers string 127.0.0.1\n" ++
        "d-i netcfg/confirm_static boolean true\n";
    try testing.expect(has(p, want));
    // After the overlay, before the late command, which stays the last line.
    try testing.expect(std.mem.indexOf(u8, p, "x\n").? < std.mem.indexOf(u8, p, want).?);
    try testing.expect(std.mem.indexOf(u8, p, want).? < std.mem.indexOf(u8, p, "late_command").?);
}

test "preseed of the options test image: every option, the doctor on the console (MX-17)" {
    const t: Test = .{ .overlay = "x\n", .key = test_key, .passphrase = null, .options = true };
    const p = try render(preseed, .{ "", .server, "uefi", &[_][]const u8{}, &[_][]const u8{}, t });
    defer testing.allocator.free(p);
    // 03 IN-14: the options question, answered in the test preseed.
    try testing.expect(has(p, "d-i zethro/options multiselect usbguard, auditd, strict\n"));
    // IN-06: the doctor's unit copied and enabled before the audit, which stays last.
    const unit = " && cp /cdrom/zethro/zethro-test-doctor.service /target/etc/systemd/system/" ++
        " && in-target systemctl enable zethro-test-doctor.service";
    try testing.expect(has(p, unit));
    try testing.expect(std.mem.indexOf(u8, p, unit).? <
        std.mem.indexOf(u8, p, "zethro-di questions").?);
}

test "preseed refuses a key or passphrase that would break its line" {
    const bad = [_]Test{
        .{ .overlay = "", .key = test_key ++ "\nd-i x/y string z", .passphrase = null },
        .{ .overlay = "", .key = test_key, .passphrase = "short" },
        .{ .overlay = "", .key = test_key, .passphrase = "0123456789abcdef0123456789abcdef x" },
    };
    for (bad) |t| {
        var out: Io.Writer.Allocating = .init(testing.allocator);
        defer out.deinit();
        try testing.expectError(
            error.BadTestValue,
            preseed(&out.writer, "", .server, "uefi", &.{}, &.{}, t),
        );
    }
}

test "grub menu: four entries, the plain and the custom one of each edition; nothing else" {
    const g = try render(
        grubMenu,
        .{Menu{ .edition = .server, .testing = false, .version = "0.6" }},
    );
    defer testing.allocator.free(g);
    // 03 sec. 1, D10.10: desktop, server, then each with custom partitioning, in that order.
    const order = [_][]const u8{
        "menuentry 'Install Zethro OS desktop' {",
        "menuentry 'Install Zethro OS server' {",
        "menuentry 'Install Zethro OS desktop (custom partitioning)' {",
        "menuentry 'Install Zethro OS server (custom partitioning)' {",
    };
    var at: usize = 0;
    for (order) |o| {
        const i = std.mem.indexOfPos(u8, g, at, o) orelse return error.Missing;
        at = i + o.len;
    }
    try testing.expectEqual(@as(usize, 4), std.mem.count(u8, g, "menuentry "));
    try testing.expect(!has(g, "Rescue") and !has(g, "rescue/enable"));
    try testing.expect(!has(g, "priority=low"));
    // IN-18: the custom entry is the plain one's install with zethro/custom=true.
    try testing.expect(has(g, "auto=true preseed/file=/cdrom/preseed/zethro-server-uefi.cfg " ++
        "partman-auto/expert_recipe_file=/cdrom/preseed/partman-uefi.recipe zethro/custom=true " ++
        "theme=dark vga=788 --- quiet"));
    try testing.expect(has(g, "auto=true preseed/file=/cdrom/preseed/zethro-desktop-uefi.cfg " ++
        "partman-auto/expert_recipe_file=/cdrom/preseed/partman-uefi.recipe zethro/custom=true "));
    try testing.expectEqual(@as(usize, 2), std.mem.count(u8, g, "zethro/custom=true"));
    // The word of Debian's advanced install is in no title (D10.10).
    try testing.expectEqual(@as(usize, 4), std.mem.count(u8, g, "expert_recipe_file"));
    try testing.expectEqual(@as(usize, 4), std.mem.count(u8, g, "expert"));
    try testing.expect(!has(g, "console=ttyS0"));
    try testing.expect(!has(g, "set timeout"));
    const t = try render(
        grubMenu,
        .{Menu{ .edition = .server, .testing = true, .version = "0.6" }},
    );
    defer testing.allocator.free(t);
    try testing.expect(has(t, "set timeout=3"));
    try testing.expect(has(t, "terminal_output serial console"));
    try testing.expect(has(t, "preseed/file=/cdrom/preseed/zethro-server-uefi-test.cfg"));
    // 03 IN-10: the test entry at the product's priority, so the audit sees what a user sees.
    try testing.expect(has(t, " priority=high "));
    try testing.expect(!has(t, "priority=critical"));
    try testing.expect(has(t, "--- console=ttyS0,115200n8"));
}

test "grub menu: the theme of 04 sec. 2.1 and the skin initrd on every graphical entry" {
    const g = try render(
        grubMenu,
        .{Menu{ .edition = .server, .testing = false, .version = "0.6" }},
    );
    defer testing.allocator.free(g);
    // BT-01: Debian's graphical terminal set-up, then the theme from the image.
    // 04 BT-02: GRUB's own font by name, which Secure Boot allows, as Debian's image loads it.
    try testing.expect(has(g, "  font=unicode\n"));
    try testing.expect(has(g, "if loadfont $font ; then\n"));
    try testing.expect(!has(g, "dejavu"));
    try testing.expect(has(g, "  terminal_output gfxterm\n"));
    try testing.expect(has(g, "set theme=/boot/grub/zethro/theme.txt\n"));
    // IN-12: Debian's initrd first, the skin after it; the dark variant.
    const both = "    initrd /install.amd/gtk/initrd.gz /install.amd/gtk/zethro-skin.cpio\n";
    try testing.expectEqual(@as(usize, 4), std.mem.count(u8, g, both));
    try testing.expectEqual(@as(usize, 4), std.mem.count(u8, g, " theme=dark "));
    // IN-10: the test entry logs the debconf protocol; it runs the text frontend, no skin.
    const t = try render(
        grubMenu,
        .{Menu{ .edition = .desktop, .testing = true, .version = "0.6" }},
    );
    defer testing.allocator.free(t);
    try testing.expect(has(t, " DEBCONF_DEBUG=developer "));
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, t, "DEBCONF_DEBUG"));
    try testing.expect(has(t, "    initrd /install.amd/initrd.gz\n"));
    // 03 IN-06: the test image's menu on the serial line and, with the theme, the screen.
    try testing.expect(has(t, "terminal_input serial console\n"));
    try testing.expect(has(t, "terminal_output serial gfxterm\n"));
    try testing.expect(has(t, "set theme=/boot/grub/zethro/theme.txt\n"));
    try testing.expect(has(t, "if loadfont $font ; then\n"));
}

test "isolinux menu: BIOS recipe; desktop image lists desktop first; the skin" {
    const m = try render(
        isolinuxMenu,
        .{Menu{ .edition = .desktop, .testing = false, .version = "0.6" }},
    );
    defer testing.allocator.free(m);
    try testing.expect(
        has(m, "partman-auto/expert_recipe_file=/cdrom/preseed/partman-bios.recipe"),
    );
    try testing.expect(
        std.mem.indexOf(u8, m, "Install Zethro OS desktop").? <
            std.mem.indexOf(u8, m, "Install Zethro OS server").?,
    );
    try testing.expect(has(m, "label entry3\n    menu label Install Zethro OS server " ++
        "(custom partitioning)\n"));
    try testing.expect(!has(m, "label entry4"));
    try testing.expect(!has(m, "serial 0"));
    // 04 sec. 2.1: vesamenu with the skin's settings and the version in the title.
    try testing.expect(std.mem.startsWith(u8, m, "ui vesamenu.c32\ninclude zethro.cfg\n" ++
        "menu title Zethro OS 0.6\n"));
    try testing.expectEqual(@as(usize, 4), std.mem.count(u8, m, "append initrd=" ++
        "/install.amd/gtk/initrd.gz,/install.amd/gtk/zethro-skin.cpio "));
    const t = try render(
        isolinuxMenu,
        .{Menu{ .edition = .desktop, .testing = true, .version = "0.6" }},
    );
    defer testing.allocator.free(t);
    try testing.expect(std.mem.startsWith(u8, t, "serial 0 115200\n"));
    try testing.expect(has(t, "timeout 30"));
    // 03 IN-06: the boot: prompt, so a screenshot cell can type entry1 (09 MX-16).
    try testing.expect(has(t, "prompt 1\n"));
    try testing.expect(!has(t, "prompt 0"));
    try testing.expect(has(t, "label entry1\n"));
    try testing.expect(has(t, "preseed/file=/cdrom/preseed/zethro-desktop-bios-test.cfg"));
    try testing.expect(has(t, "preseed/file=/cdrom/preseed/zethro-desktop-bios.cfg"));
    try testing.expect(has(t, "append initrd=/install.amd/initrd.gz preseed/file"));
}

test "test menus: the screens entry second, graphical with the skin, its own preseed (MX-16)" {
    const g = try render(
        grubMenu,
        .{Menu{ .edition = .server, .testing = true, .version = "0.8" }},
    );
    defer testing.allocator.free(g);
    const first = std.mem.indexOf(u8, g, "menuentry 'Install Zethro OS server, unattended test'").?;
    const screens = std.mem.indexOf(u8, g, "menuentry 'Install Zethro OS server, screens'").?;
    const product = std.mem.indexOf(u8, g, "menuentry 'Install Zethro OS server'").?;
    try testing.expect(first < screens and screens < product);
    try testing.expect(has(g, "preseed/file=/cdrom/preseed/zethro-server-uefi-screens.cfg "));
    const both = "    initrd /install.amd/gtk/initrd.gz /install.amd/gtk/zethro-skin.cpio\n";
    try testing.expectEqual(@as(usize, 6), std.mem.count(u8, g, both));
    const m = try render(
        isolinuxMenu,
        .{Menu{ .edition = .server, .testing = true, .version = "0.8" }},
    );
    defer testing.allocator.free(m);
    try testing.expect(has(m, "label entry1\n    menu label Install Zethro OS server, screens\n"));
    try testing.expect(has(m, "preseed/file=/cdrom/preseed/zethro-server-bios-screens.cfg "));
    // The product image has no such entry.
    const p = try render(
        grubMenu,
        .{Menu{ .edition = .server, .testing = false, .version = "0.8" }},
    );
    defer testing.allocator.free(p);
    try testing.expect(!has(p, "screens"));
}

test "sources name the live mirror and the security origin" {
    const b: base.Base = .{
        .suite = "trixie",
        .release = "13.7",
        .components = &.{ "main", "non-free-firmware" },
        .mirror = "https://deb.debian.org/debian",
        .security_mirror = "https://security.debian.org/debian-security",
        .snapshot_mirror = "https://snapshot.debian.org/archive/debian",
        .snapshot = "20260913T000000Z",
        .image = .{
            .name = "debian-13.0.0-amd64-DVD-1.iso",
            .sha256 = "c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92",
            .url = "https://cdimage.debian.org/debian-cd/13.0.0/amd64/iso-dvd",
        },
    };
    const s = try render(sources, .{b});
    defer testing.allocator.free(s);
    try testing.expect(
        has(s, "URIs: https://deb.debian.org/debian\nSuites: trixie trixie-updates\n" ++
            "Components: main non-free-firmware\n"),
    );
    try testing.expect(
        has(s, "URIs: https://security.debian.org/debian-security\nSuites: trixie-security\n"),
    );
    try testing.expect(has(s, "Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg\n"));
}

test "pending list: one name per line" {
    const p = try render(pendingList, .{&[_][]const u8{ "nmap", "tmux" }});
    defer testing.allocator.free(p);
    try testing.expect(std.mem.endsWith(u8, p, "nmap\ntmux\n"));
}

test "the product preseed answers the package questions of stage 1 (03-installer IN-13)" {
    const limit: std.Io.Limit = .limited(1 << 20);
    const p = "conf/preseed/zethro.cfg";
    const text = try std.Io.Dir.cwd().readFileAlloc(testing.io, p, testing.allocator, limit);
    defer testing.allocator.free(text);
    try testing.expect(has(text, "\niperf3 iperf3/start_daemon boolean false\n"));
    try testing.expect(has(text, "\nsysstat sysstat/enable boolean true\n"));
}

test {
    _ = @import("imagefiles_entries_test.zig");
}
