// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The text of the files the image builder adds to the base image (03-installer sec. 1 and
//! 2): the package selection, the preseed of each edition, the boot menus of GRUB (UEFI) and
//! isolinux (BIOS), the sources file of the installed system, and the pending list.
//!
//! Every value written here passed an allow-list before (package names by `pkglist.zig`, base
//! fields by `base.zig`); the fixed text is the chapter's. Test-only content (IN-06) is written
//! only when the caller passes a test overlay.

const std = @import("std");
const Io = std.Io;
pub const pkglist = @import("pkglist.zig");
pub const base = @import("base.zig");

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

/// The test values of one test image (IN-06): the overlay of `conf/preseed/test.cfg`, the
/// test public key as the answer of question 6 (IN-09), and the passphrase of question 4, or
/// null for a plain install. Both are generated per build and checked here, since each ends
/// up on one preseed line.
pub const Test = struct {
    overlay: []const u8,
    key: []const u8,
    passphrase: ?[]const u8,
    /// 09-testing MX-08: the installer's network questions answered with a static address.
    static: bool = false,
    /// 09-testing MX-17: the options answered, the doctor on the console.
    options: bool = false,
    /// 09-testing MX-16: the custom cells' preseed, question 4 yes without a passphrase.
    custom: bool = false,
    /// 09-testing MX-20: the driven entry's preseed, no passphrase, the audit of IN-18.
    driven: bool = false,
};

/// The static address of 09-testing MX-08 on QEMU's user network, 10.0.2.0/24.
const static_answers =
    \\# 09-testing MX-08: a static address on QEMU's user network; a name server that refuses
    \\# at once, since netcfg takes the gateway for a blank answer, and the gateway drops queries.
    \\d-i netcfg/disable_autoconfig boolean true
    \\d-i netcfg/get_ipaddress string 10.0.2.20
    \\d-i netcfg/get_netmask string 255.255.255.0
    \\d-i netcfg/get_gateway string 10.0.2.2
    \\d-i netcfg/get_nameservers string 127.0.0.1
    \\d-i netcfg/confirm_static boolean true
    \\
;

pub const PreseedError = error{BadTestValue} || Io.Writer.Error;

/// One edition's preseed for one firmware: the shared file, then the package include with
/// the firmware's boot loader last (02-base PK-05) and the late command, which asks question
/// 6 after `late.sh` (IN-09); with `test_values`, the overlay, questions 4 and 6 answered, the
/// test sudoers entry, and the question audit last (IN-06, IN-10).
pub fn preseed(
    w: *Io.Writer,
    common: []const u8,
    edition: Edition,
    firmware: []const u8,
    install: []const []const u8,
    boot: []const []const u8,
    test_values: ?Test,
) PreseedError!void {
    if (test_values) |t| try checkTest(t);
    try w.writeAll(common);
    try w.print("\n# Edition {t}: written by tools/image.zig (IN-02, IN-03).\n", .{edition});
    // IN-26 first: no preseed from DHCP; then IN-19 the title, IN-25 the country short list.
    try w.writeAll("d-i preseed/early_command string " ++
        "echo 'dhcp_preseed_url() { :; }' >>/lib/preseed/preseed.sh && " ++
        "debconf-loadtemplate debian-installer /cdrom/preseed/title.templates && " ++
        "debconf-loadtemplate debian-installer /cdrom/preseed/country.templates\n");
    try w.writeAll("d-i pkgsel/include string");
    for (install) |name| try w.print(" {s}", .{name});
    for (boot) |name| try w.print(" {s}", .{name});
    try w.writeAll("\n");
    // IN-08, IN-14, IN-21: questions 4 to 6, then a preseeded answer of the options.
    try w.print("d-i partman/early_command string sh /cdrom/preseed/encrypt.sh" ++
        " && sh /cdrom/preseed/options.sh ask {t}\n", .{edition});
    if (test_values) |t| try testAnswers(w, t);
    try w.print(
        "d-i preseed/late_command string sh /cdrom/preseed/late.sh {t}" ++
            " && sh /cdrom/preseed/sshkey.sh write && sh /cdrom/preseed/options.sh write" ++
            " && sh /cdrom/preseed/lastnote.sh",
        .{edition},
    );
    if (test_values) |t| {
        // IN-06: the test sudoers entry, checked by visudo.
        try w.writeAll(" && cp /cdrom/zethro/90-zethro-test /target/etc/sudoers.d/90-zethro-test" ++
            " && chmod 0440 /target/etc/sudoers.d/90-zethro-test" ++
            " && in-target visudo -cf /etc/sudoers.d/90-zethro-test");
        // 09-testing MX-09: the zethro source names the runner's file server.
        try w.writeAll(" && cp /cdrom/zethro/zethro-test.sources" ++
            " /target/etc/apt/sources.list.d/zethro.sources");
        // IN-06: the desktop test image logs the test user in after the greeter has shown.
        if (edition == .desktop) try w.writeAll(
            " && mkdir -p /target/etc/lightdm/lightdm.conf.d" ++
                " && cp /cdrom/zethro/90-zethro-test.conf /target/etc/lightdm/lightdm.conf.d/",
        );
        // IN-06: the options variant runs the doctor on the console after stage 2 (MX-17).
        if (t.options) try w.writeAll(
            " && cp /cdrom/zethro/zethro-test-doctor.service /target/etc/systemd/system/" ++
                " && in-target systemctl enable zethro-test-doctor.service",
        );
        try auditCommand(w, edition, firmware, t.driven);
    }
    try w.writeAll("\n");
}

/// IN-10: the audit, last; H-43: a driven cell's mounts first, the audit judged by the cell.
fn auditCommand(w: *Io.Writer, edition: Edition, fw: []const u8, driven: bool) !void {
    const mounts = "grep ' /target' /proc/mounts >/dev/console && { ";
    const d: [4][]const u8 = .{ "-custom", "custom-test.cfg custom", mounts, " || true; }" };
    const c: [4][]const u8 = if (driven) d else .{ "", "test.cfg", "", "" };
    try w.print(
        " && {s}/tmp/zethro-di questions /var/log/syslog /cdrom/preseed/zethro-{t}-{s}{s}.cfg" ++
            " /cdrom/preseed/zethro-{t}-{s}-{s} >/dev/console 2>&1{s}",
        .{ c[2], edition, fw, c[0], edition, fw, c[1], c[3] },
    );
}

/// IN-06: the overlay, questions 4 and 6 answered, the static address of MX-08 and the
/// options of IN-14 for the variants that take them.
fn testAnswers(w: *Io.Writer, t: Test) Io.Writer.Error!void {
    try w.print("\n{s}\n", .{t.overlay});
    try w.writeAll("# IN-06: question 4 with the passphrase of this build; question 6," ++
        " the test key.\n");
    try w.print("d-i zethro/encrypt boolean {}\n", .{t.passphrase != null or t.custom});
    if (t.passphrase) |p| if (!t.driven) try w.print(
        "d-i partman-crypto/passphrase password {s}\n" ++
            "d-i partman-crypto/passphrase-again password {s}\n",
        .{ p, p },
    );
    try w.print("d-i zethro/ssh-key string {s}\n", .{t.key});
    if (t.static) try w.writeAll(static_answers);
    // IN-14: no option, so a custom cell reaches partman's menu (MX-16).
    if (t.custom) try w.writeAll("d-i zethro/options multiselect\n");
    // IN-14: every security option, the options variant alone.
    if (t.options) try w.writeAll("# IN-14: the options variant (09-testing MX-17).\n" ++
        "d-i zethro/options multiselect usbguard, auditd, strict\n");
}

/// The key one line of printable ASCII; the passphrase 24 to 64 letters and digits.
fn checkTest(t: Test) error{BadTestValue}!void {
    if (t.key.len == 0) return error.BadTestValue;
    for (t.key) |c| if (c < 0x20 or c > 0x7e) return error.BadTestValue;
    const p = t.passphrase orelse return;
    if (p.len < 24 or p.len > 64) return error.BadTestValue;
    for (p) |c| if (!std.ascii.isAlphanumeric(c)) return error.BadTestValue;
}

pub const Menu = struct {
    edition: Edition,
    testing: bool,
    /// `MAJOR.MINOR`, in the isolinux title (04 sec. 2.1).
    version: []const u8,
};

const kernel = "/install.amd/vmlinuz";
/// IN-06: the unattended test install runs the text frontend on the first serial port and
/// passes the console to the installed system (the options after `---`).
/// IN-10: it also logs the debconf protocol for the question audit, at the priority the
/// product install uses, Debian's default, so the audit sees what a user sees.
const test_options = "auto=true priority=high DEBIAN_FRONTEND=text DEBCONF_DEBUG=developer" ++
    " console=ttyS0,115200n8 --- console=ttyS0,115200n8";
/// IN-12: the graphical entries load the skin after Debian's initrd.
const gtk_initrd = "/install.amd/gtk/initrd.gz";
const skin_initrd = "/install.amd/gtk/zethro-skin.cpio";

/// `screens` and `custom_screens`: the graphical entries of a test image for the screenshot
/// and custom cells (IN-06, MX-16). `custom`: the plain entry's install with partman's menu
/// in place of question 5 (03-installer IN-18).
const Entry = union(enum) {
    testing: Edition,
    screens: Edition,
    custom_screens: Edition,
    custom_testing: Edition,
    language: Edition,
    install: Edition,
    custom: Edition,
};

/// The menu in order: the test, screens, custom screens, custom test and language entries first
/// in test images, then the two of the image's own edition, 03-installer sec. 1 (D10.17, H-34):
/// its install and its install with custom partitioning.
fn menuEntries(menu: Menu) [7]?Entry {
    return .{
        if (menu.testing) .{ .testing = menu.edition } else null,
        if (menu.testing) .{ .screens = menu.edition } else null,
        if (menu.testing) .{ .custom_screens = menu.edition } else null,
        if (menu.testing) .{ .custom_testing = menu.edition } else null,
        if (menu.testing) .{ .language = menu.edition } else null,
        .{ .install = menu.edition },
        .{ .custom = menu.edition },
    };
}

pub fn title(w: *Io.Writer, e: Entry) !void {
    switch (e) {
        .testing => |ed| try w.print("Install Zethro OS {t}, unattended test", .{ed}),
        .screens => |ed| try w.print("Install Zethro OS {t}, screens", .{ed}),
        .custom_screens => |ed| try w.print("Install Zethro OS {t}, custom screens", .{ed}),
        .custom_testing => |ed| try w.print(
            "Install Zethro OS {t}, custom partitioning test",
            .{ed},
        ),
        .language => |ed| try w.print("Install Zethro OS {t}, language screens", .{ed}),
        .install => |ed| try w.print("Install Zethro OS {t}", .{ed}),
        .custom => |ed| try w.print("Install Zethro OS {t} (custom partitioning)", .{ed}),
    }
}

/// The initrds of an entry, joined by `sep`: the text installer for the test entry, the
/// graphical one with the skin after it for the rest (IN-12).
pub fn initrd(w: *Io.Writer, e: Entry, sep: []const u8) !void {
    if (e == .testing or e == .custom_testing) return w.writeAll("/install.amd/initrd.gz");
    try w.print("{s}{s}{s}", .{ gtk_initrd, sep, skin_initrd });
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
        .custom_testing => |ed| try w.print(
            "preseed/file=/cdrom/preseed/zethro-{t}-{s}-custom-test.cfg zethro/custom=true {s}",
            .{ ed, recipe, test_options },
        ),
        .install => |ed| try w.print(
            "auto=true preseed/file=/cdrom/preseed/zethro-{t}-{s}.cfg {s}{s}.recipe " ++
                "theme=dark vga=788 --- quiet",
            .{ ed, recipe, recipe_file, recipe },
        ),
        .screens, .language => |ed| try w.print(
            "auto=true preseed/file=/cdrom/preseed/zethro-{t}-{s}-{t}.cfg {s}{s}.recipe " ++
                "theme=dark vga=788 --- quiet",
            .{ ed, recipe, e, recipe_file, recipe },
        ),
        .custom_screens => |ed| try w.print(
            "auto=true preseed/file=/cdrom/preseed/zethro-{t}-{s}-custom-screens.cfg " ++
                "zethro/custom=true theme=dark vga=788 --- quiet",
            .{ ed, recipe },
        ),
        .custom => |ed| try w.print(
            "auto=true preseed/file=/cdrom/preseed/zethro-{t}-{s}-custom.cfg " ++
                "zethro/custom=true theme=dark vga=788 --- quiet",
            .{ ed, recipe },
        ),
    }
}

/// `/boot/grub/grub.cfg` for UEFI boots: Debian's graphical terminal and the Zethro theme of
/// the image in GRUB's own font (04 sec. 2.1, BT-01, BT-02); on a test image also the serial
/// console, which the cells read (IN-06).
pub fn grubMenu(w: *Io.Writer, menu: Menu) !void {
    // IN-06: a test image's menu also on the serial line, which the cells read.
    if (menu.testing) try w.writeAll("serial --unit=0 --speed=115200\n");
    // 04 BT-02: GRUB's own font by name, as Debian's image loads it; under Secure Boot its
    // GRUB loads no font from a disk.
    try w.writeAll(
        \\if [ x$feature_default_font_path = xy ] ; then
        \\  font=unicode
        \\else
        \\  font=$prefix/font.pf2
        \\fi
        \\if loadfont $font ; then
        \\  set gfxmode=1024x768,800x600,auto
        \\  set gfxpayload=keep
        \\  insmod efi_gop
        \\  insmod efi_uga
        \\  insmod video_bochs
        \\  insmod video_cirrus
        \\  insmod gfxterm
        \\  insmod png
        \\
    );
    try w.writeAll(if (menu.testing)
        "  terminal_output serial gfxterm\nelse\n  terminal_output serial console\nfi\n"
    else
        "  terminal_output gfxterm\nfi\n");
    try w.writeAll(
        \\set theme=/boot/grub/zethro/theme.txt
        \\
    );
    if (menu.testing) try w.writeAll(
        \\terminal_input serial console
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
        try w.writeAll("\n    initrd ");
        try initrd(w, e, " ");
        try w.writeAll("\n}\n");
    }
}

/// `/isolinux/isolinux.cfg` for BIOS boots.
pub fn isolinuxMenu(w: *Io.Writer, menu: Menu) !void {
    if (menu.testing) {
        // 03 IN-06: the boot: prompt for 3 s, for a screenshot cell's entry1 (09 MX-16).
        try w.writeAll("serial 0 115200\ndefault entry0\ntimeout 30\nprompt 1\n");
    } else try w.print(
        "ui vesamenu.c32\ninclude zethro.cfg\nmenu title Zethro OS {s}\ntimeout 0\n",
        .{menu.version},
    );
    var i: usize = 0;
    for (menuEntries(menu)) |slot| {
        const e = slot orelse continue;
        try w.print("label entry{d}\n    menu label ", .{i});
        try title(w, e);
        try w.print("\n    kernel {s}\n    append initrd=", .{kernel});
        try initrd(w, e, ",");
        try w.writeAll(" ");
        try options(w, e, "bios");
        try w.writeAll("\n");
        i += 1;
    }
}

/// IN-20: the image's label, `/.disk/info`.
pub fn diskInfo(w: *Io.Writer, version: []const u8, edition: Edition) Io.Writer.Error!void {
    try w.print("Zethro OS {s} {t} amd64", .{ version, edition });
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

test {
    _ = @import("imagefiles_test.zig");
}
