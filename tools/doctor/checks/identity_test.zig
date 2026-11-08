// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of the doctor's identity checks (09-testing sec. 5, D10.6): `/etc/os-release`,
//! the UEFI entry the machine booted, the conffiles `dpkg --verify` names, and every Zethro
//! file answering `zethro why`.

const std = @import("std");
const fake = @import("../../setup/fake.zig");
const Report = @import("../report.zig").Report;
const identity = @import("identity.zig");

const testing = std.testing;

const good_os =
    \\NAME="Zethro OS"
    \\PRETTY_NAME="Zethro OS 1.0.1 (built on Debian 13)"
    \\ID=zethro
    \\ID_LIKE=debian
    \\VERSION_ID="1.0.1"
    \\VERSION_CODENAME=trixie
    \\
;

test "osReleaseOk: Zethro's fields and the release (IN-16)" {
    try identity.osReleaseOk(good_os, "1.0.1");
    try testing.expectError(error.WrongRelease, identity.osReleaseOk(good_os, "1.0.2"));
    const debian = "NAME=\"Debian GNU/Linux\"\nID=debian\nVERSION_ID=\"13\"\n" ++
        "VERSION_CODENAME=trixie\n";
    try testing.expectError(error.NotZethro, identity.osReleaseOk(debian, "1.0.1"));
    const no_codename = "NAME=\"Zethro OS\"\nID=zethro\nID_LIKE=debian\nVERSION_ID=\"1.0.1\"\n";
    try testing.expectError(error.NoCodename, identity.osReleaseOk(no_codename, "1.0.1"));
}

const efi =
    "BootCurrent: 0004\nTimeout: 0 seconds\nBootOrder: 0004,0001,0000\n" ++
    "Boot0000* UiApp\tFvVol(7cb8bdc9-f8eb-4f34-aaea-3ee4af6516a1)\n" ++
    "Boot0001* UEFI QEMU HARDDISK QM00001 \tPciRoot(0x0)/Pci(0x1,0x0)\n" ++
    "Boot0004* Zethro OS\tHD(1,GPT,48be76fc,0x800,0x100000)/\\EFI\\debian\\shimx64.efi\n";

test "efiEntryOk: the first entry of BootOrder is Zethro OS (IN-16, ST-18)" {
    try identity.efiEntryOk(efi);
    const debian = "BootCurrent: 0003\nBootOrder: 0003\nBoot0003* debian\tHD(1)\n";
    try testing.expectError(error.NotLabelled, identity.efiEntryOk(debian));
    const later = "BootCurrent: 0004\nBootOrder: 0001,0004\nBoot0001* UiApp\tFv\n" ++
        "Boot0004* Zethro OS\tHD(1)\n";
    try testing.expectError(error.NotFirst, identity.efiEntryOk(later));
    // After an update, before the reboot: booted from debian, Zethro OS first for the next.
    const updated = "BootCurrent: 0003\nBootOrder: 0005,0003\nBoot0003* debian\tHD(1)\n" ++
        "Boot0005* Zethro OS\tHD(1)\n";
    try identity.efiEntryOk(updated);
    try testing.expectError(error.NoOrder, identity.efiEntryOk("Boot0001* x\n"));
}

test "changedConffiles: the conffiles dpkg --verify names (ST-18)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const out = "??5?????? c /etc/adduser.conf\n??5??????   /usr/share/doc/x/README\n" ++
        "missing   c /etc/default/x\n";
    const got = try identity.changedConffiles(a.allocator(), out);
    try testing.expectEqual(@as(usize, 2), got.len);
    try testing.expectEqualStrings("/etc/adduser.conf", got[0]);
    try testing.expectEqualStrings("/etc/default/x", got[1]);
}

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

test "zethroFiles: every managed file answers; one without a rule fails (09 sec. 5)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write("etc/ssh/sshd_config.d/10-zethro.conf", "# Managed by zethro-setup; rule " ++
        "SS-01; edit /etc/zethro/local/10-zethro.conf instead\nPort 22\n");
    try t.write("etc/hostname", "h1\n");
    try t.fake.answer("dpkg-query -W", "zethro-setup\t1.0.1\n");
    try t.fake.answer("dpkg-query -L", "/usr/sbin/zethro-setup\n");
    try t.write("usr/sbin/zethro-setup", "\x7fELF");
    try t.write("usr/share/doc/zethro-setup/changelog", "zethro-setup (1.0.1) zethro; " ++
        "urgency=medium\n\n  * D10.5, D10.6\n");
    var r = report(t);
    try identity.zethroFiles(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try t.write("etc/zethro/broken.conf", "# Managed by zethro-setup; rule ; edit x instead\n");
    var f = report(t);
    try identity.zethroFiles(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
}
