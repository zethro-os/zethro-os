// SPDX-License-Identifier: BSD-2-Clause
//! The text of the files the image builder adds to the base image (03-installer sec. 1 and
//! 2): the package selection, the preseed of each edition, the boot menus of GRUB (UEFI) and
//! isolinux (BIOS), the sources file of the installed system, and the pending list.
//!
//! Every value written here passed an allow-list before (package names by `pkglist.zig`, base
//! fields by `base.zig`); the fixed text is the chapter's. Test-only content (IN-06) is written
//! only when the caller passes a test overlay.

const std = @import("std");
const Io = std.Io;
const pkglist = @import("pkglist.zig");
const base = @import("base.zig");

pub const Edition = pkglist.Edition;

/// What stage 1 installs and what it leaves to the `apt` step of stage 2 (IN-02).
pub const Selection = struct {
    install: []const []const u8,
    pending: []const []const u8,

    pub fn deinit(s: Selection, gpa: std.mem.Allocator) void {
        gpa.free(s.install);
        gpa.free(s.pending);
    }
};

/// Package name of a pool path such as `/pool/main/c/curl/curl_8.14.1-2_amd64.deb`, or null
/// when the path is not a valid `.deb` name.
pub fn poolName(path: []const u8) ?[]const u8 {
    const file = std.fs.path.basename(path);
    if (!std.mem.endsWith(u8, file, ".deb")) return null;
    const name = file[0 .. std.mem.indexOfScalar(u8, file, '_') orelse return null];
    return if (pkglist.validName(name)) name else null;
}

/// Splits the edition's packages into those the image holds and the rest. Packages this
/// repository builds (`zethro-*`, 01-overview sec. 5) are in neither: they arrive with their
/// increments. Names borrow from `lists`.
pub fn select(
    gpa: std.mem.Allocator,
    lists: []const pkglist.List,
    pool: *const std.StringHashMapUnmanaged(void),
) !Selection {
    var install: std.ArrayList([]const u8) = .empty;
    defer install.deinit(gpa);
    var pending: std.ArrayList([]const u8) = .empty;
    defer pending.deinit(gpa);
    for (lists) |l| for (l.entries) |e| {
        if (std.mem.startsWith(u8, e.name, "zethro-")) continue;
        try (if (pool.contains(e.name)) &install else &pending).append(gpa, e.name);
    };
    const in = try install.toOwnedSlice(gpa);
    errdefer gpa.free(in);
    return .{ .install = in, .pending = try pending.toOwnedSlice(gpa) };
}

/// One edition's preseed for one firmware: the shared file, then the package include with
/// the firmware's boot loader last (02-base PK-05) and the late command; with
/// `test_overlay`, the overlay, the test key and the test sudoers entry follow (IN-06).
pub fn preseed(
    w: *Io.Writer,
    common: []const u8,
    edition: Edition,
    install: []const []const u8,
    boot: []const []const u8,
    test_overlay: ?[]const u8,
) !void {
    try w.writeAll(common);
    try w.print("\n# Edition {t}: written by tools/image.zig (IN-02, IN-03).\n", .{edition});
    try w.writeAll("d-i pkgsel/include string");
    for (install) |name| try w.print(" {s}", .{name});
    for (boot) |name| try w.print(" {s}", .{name});
    try w.writeAll("\n");
    if (test_overlay) |overlay| try w.print("\n{s}\n", .{overlay});
    try w.print("d-i preseed/late_command string sh /cdrom/preseed/late.sh {t}", .{edition});
    // IN-06: the test key for the user of conf/preseed/test.cfg; test images only.
    if (test_overlay != null) try w.writeAll(" && mkdir -p /target/home/tester/.ssh" ++
        " && cp /cdrom/zethro/test_key.pub /target/home/tester/.ssh/authorized_keys" ++
        " && in-target chown -R tester:tester /home/tester/.ssh" ++
        " && in-target chmod 700 /home/tester/.ssh" ++
        " && cp /cdrom/zethro/90-zethro-test /target/etc/sudoers.d/90-zethro-test" ++
        " && chmod 0440 /target/etc/sudoers.d/90-zethro-test" ++
        " && in-target visudo -cf /etc/sudoers.d/90-zethro-test");
    // IN-06: the desktop test image logs the test user in after the greeter has shown.
    if (test_overlay != null and edition == .desktop) try w.writeAll(
        " && mkdir -p /target/etc/lightdm/lightdm.conf.d" ++
            " && cp /cdrom/zethro/90-zethro-test.conf /target/etc/lightdm/lightdm.conf.d/",
    );
    try w.writeAll("\n");
}

pub const Menu = struct { edition: Edition, testing: bool };

const kernel = "/install.amd/vmlinuz";
/// IN-06: the unattended test install runs the text frontend on the first serial port and
/// passes the console to the installed system (the options after `---`).
const test_options = "auto=true priority=critical DEBIAN_FRONTEND=text console=ttyS0,115200n8" ++
    " --- console=ttyS0,115200n8";

const Entry = union(enum) { testing: Edition, install: Edition, expert, rescue };

/// The menu in order: the test entry first in test images, the image's edition before the
/// other one, then expert and rescue (03-installer sec. 1).
fn menuEntries(menu: Menu) [5]?Entry {
    const other: Edition = if (menu.edition == .server) .desktop else .server;
    return .{
        if (menu.testing) .{ .testing = menu.edition } else null,
        .{ .install = menu.edition },
        .{ .install = other },
        .expert,
        .rescue,
    };
}

fn title(w: *Io.Writer, e: Entry) !void {
    switch (e) {
        .testing => |ed| try w.print("Install Zethro OS {t}, unattended test", .{ed}),
        .install => |ed| try w.print("Install Zethro OS {t}", .{ed}),
        .expert => try w.writeAll("Install (expert, all questions)"),
        .rescue => try w.writeAll("Rescue"),
    }
}

fn initrd(e: Entry) []const u8 {
    return if (e == .testing) "/install.amd/initrd.gz" else "/install.amd/gtk/initrd.gz";
}

/// Kernel options; `recipe` names the firmware, whose preseed (PK-05) and partition recipe
/// (IN-01) the entry loads.
fn options(w: *Io.Writer, e: Entry, recipe: []const u8) !void {
    const recipe_file = "partman-auto/expert_recipe_file=/cdrom/preseed/partman-";
    switch (e) {
        .testing => |ed| try w.print(
            "preseed/file=/cdrom/preseed/zethro-{t}-{s}-test.cfg {s}{s}.recipe {s}",
            .{ ed, recipe, recipe_file, recipe, test_options },
        ),
        .install => |ed| try w.print(
            "auto=true preseed/file=/cdrom/preseed/zethro-{t}-{s}.cfg {s}{s}.recipe " ++
                "vga=788 --- quiet",
            .{ ed, recipe, recipe_file, recipe },
        ),
        .expert => try w.writeAll("priority=low vga=788 ---"),
        .rescue => try w.writeAll("rescue/enable=true vga=788 --- quiet"),
    }
}

/// `/boot/grub/grub.cfg` for UEFI boots.
pub fn grubMenu(w: *Io.Writer, menu: Menu) !void {
    if (menu.testing) try w.writeAll(
        \\serial --unit=0 --speed=115200
        \\terminal_input serial console
        \\terminal_output serial console
        \\set timeout=3
        \\set default=0
        \\
    );
    for (menuEntries(menu)) |slot| {
        const e = slot orelse continue;
        try w.writeAll("menuentry '");
        try title(w, e);
        try w.print("' {{\n    linux {s} ", .{kernel});
        try options(w, e, "uefi");
        try w.print("\n    initrd {s}\n}}\n", .{initrd(e)});
    }
}

/// `/isolinux/isolinux.cfg` for BIOS boots.
pub fn isolinuxMenu(w: *Io.Writer, menu: Menu) !void {
    if (menu.testing) {
        try w.writeAll("serial 0 115200\ndefault entry0\ntimeout 30\nprompt 0\n");
    } else try w.writeAll("ui vesamenu.c32\nmenu title Zethro OS installer\ntimeout 0\n");
    var i: usize = 0;
    for (menuEntries(menu)) |slot| {
        const e = slot orelse continue;
        try w.print("label entry{d}\n    menu label ", .{i});
        try title(w, e);
        try w.print("\n    kernel {s}\n    append initrd={s} ", .{ kernel, initrd(e) });
        try options(w, e, "bios");
        try w.writeAll("\n");
        i += 1;
    }
}

/// The deb822 sources file of the installed system (IN-05).
pub fn sources(w: *Io.Writer, b: base.Base) !void {
    try w.writeAll("# Sources of the installed system (02-base sec. 1; 03-installer IN-05).\n");
    const origins = [_][2][]const u8{
        .{ b.mirror, "" },
        .{ b.security_mirror, "-security" },
    };
    for (origins, 0..) |o, i| {
        if (i > 0) try w.writeAll("\n");
        try w.print("Types: deb\nURIs: {s}\nSuites: {s}{s}", .{ o[0], b.suite, o[1] });
        if (i == 0) try w.print(" {s}-updates", .{b.suite});
        try w.writeAll("\nComponents:");
        for (b.components) |c| try w.print(" {s}", .{c});
        try w.writeAll("\nSigned-By: /usr/share/keyrings/debian-archive-keyring.gpg\n");
    }
}

/// The packages left for stage 2, one per line.
pub fn pendingList(w: *Io.Writer, pending: []const []const u8) !void {
    try w.writeAll("# List packages not on the base image; stage 2 installs them (IN-02).\n");
    for (pending) |name| try w.print("{s}\n", .{name});
}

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
    // IN-09: question 6 follows late.sh in the product's own late command.
    try testing.expect(has(p, "d-i preseed/late_command string sh /cdrom/preseed/late.sh server" ++
        " && sh /cdrom/preseed/sshkey.sh\n"));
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
        " && sh /cdrom/preseed/sshkey.sh && "));
    // IN-06: the test user may run zethro-setup alone; the file is checked by visudo.
    try testing.expect(has(p, " && cp /cdrom/zethro/90-zethro-test /target/etc/sudoers.d/"));
    try testing.expect(has(p, " && in-target visudo -cf /etc/sudoers.d/90-zethro-test"));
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

test "grub menu: both editions, expert and rescue; the test entry only in test images" {
    const g = try render(grubMenu, .{Menu{ .edition = .server, .testing = false, .version = "0.6" }});
    defer testing.allocator.free(g);
    try testing.expect(has(g, "menuentry 'Install Zethro OS server'"));
    try testing.expect(has(g, "menuentry 'Install Zethro OS desktop'"));
    try testing.expect(has(g, "menuentry 'Install (expert, all questions)'"));
    try testing.expect(has(g, "menuentry 'Rescue'"));
    try testing.expect(
        std.mem.indexOf(u8, g, "'Install Zethro OS server'").? <
            std.mem.indexOf(u8, g, "'Install Zethro OS desktop'").?,
    );
    try testing.expect(has(g, "preseed/file=/cdrom/preseed/zethro-server-uefi.cfg"));
    try testing.expect(
        has(g, "partman-auto/expert_recipe_file=/cdrom/preseed/partman-uefi.recipe"),
    );
    try testing.expect(!has(g, "console=ttyS0"));
    try testing.expect(!has(g, "set timeout"));
    const t = try render(grubMenu, .{Menu{ .edition = .server, .testing = true, .version = "0.6" }});
    defer testing.allocator.free(t);
    try testing.expect(has(t, "set timeout=3"));
    try testing.expect(has(t, "terminal_output serial console"));
    try testing.expect(has(t, "preseed/file=/cdrom/preseed/zethro-server-uefi-test.cfg"));
    try testing.expect(has(t, "priority=critical"));
    try testing.expect(has(t, "--- console=ttyS0,115200n8"));
}

test "grub menu: the theme of 04 sec. 2.1 and the skin initrd on every graphical entry" {
    const g = try render(grubMenu, .{Menu{ .edition = .server, .testing = false, .version = "0.6" }});
    defer testing.allocator.free(g);
    // BT-01: Debian's graphical terminal set-up, then the theme from the image.
    try testing.expect(has(g, "if loadfont $prefix/font.pf2 ; then\n"));
    try testing.expect(has(g, "  terminal_output gfxterm\n"));
    try testing.expect(has(g, "set theme=/boot/grub/zethro/theme.txt\n"));
    // IN-12: Debian's initrd first, the skin after it; the dark variant.
    try testing.expectEqual(@as(usize, 4), std.mem.count(u8, g, "    initrd /install.amd/gtk/initrd.gz" ++
        " /install.amd/gtk/zethro-skin.cpio\n"));
    try testing.expectEqual(@as(usize, 4), std.mem.count(u8, g, " theme=dark "));
    // IN-10: the test entry logs the debconf protocol; it runs the text frontend, no skin.
    const t = try render(grubMenu, .{Menu{ .edition = .desktop, .testing = true, .version = "0.6" }});
    defer testing.allocator.free(t);
    try testing.expect(has(t, " DEBCONF_DEBUG=developer "));
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, t, "DEBCONF_DEBUG"));
    try testing.expect(has(t, "    initrd /install.amd/initrd.gz\n"));
    try testing.expect(!has(t, "set theme="));
}

test "isolinux menu: BIOS recipe; desktop image lists desktop first; the skin" {
    const m = try render(isolinuxMenu, .{Menu{ .edition = .desktop, .testing = false, .version = "0.6" }});
    defer testing.allocator.free(m);
    try testing.expect(
        has(m, "partman-auto/expert_recipe_file=/cdrom/preseed/partman-bios.recipe"),
    );
    try testing.expect(
        std.mem.indexOf(u8, m, "Install Zethro OS desktop").? <
            std.mem.indexOf(u8, m, "Install Zethro OS server").?,
    );
    try testing.expect(!has(m, "serial 0"));
    // 04 sec. 2.1: vesamenu with the skin's settings and the version in the title.
    try testing.expect(std.mem.startsWith(u8, m, "ui vesamenu.c32\ninclude zethro.cfg\n" ++
        "menu title Zethro OS 0.6\n"));
    try testing.expectEqual(@as(usize, 4), std.mem.count(u8, m, "append initrd=" ++
        "/install.amd/gtk/initrd.gz,/install.amd/gtk/zethro-skin.cpio "));
    const t = try render(isolinuxMenu, .{Menu{ .edition = .desktop, .testing = true, .version = "0.6" }});
    defer testing.allocator.free(t);
    try testing.expect(std.mem.startsWith(u8, t, "serial 0 115200\n"));
    try testing.expect(has(t, "timeout 30"));
    try testing.expect(has(t, "preseed/file=/cdrom/preseed/zethro-desktop-bios-test.cfg"));
    try testing.expect(has(t, "preseed/file=/cdrom/preseed/zethro-desktop-bios.cfg"));
    try testing.expect(has(t, "append initrd=/install.amd/initrd.gz preseed/file"));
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
