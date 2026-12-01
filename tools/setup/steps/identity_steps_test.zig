// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of the names stage 2 keeps (03-installer ST-18): `os-release`, `issue` and the
//! login message in the step `grub`, Debian's files diverted, GRUB regenerated after them;
//! Zethro's `adduser.conf` and fastfetch's configuration in the step `shell`.

const std = @import("std");
const fake = @import("../fake.zig");
const identity = @import("../identity.zig");
const grub = @import("grub.zig");
const shell = @import("shell.zig");

const testing = std.testing;

const divert_os = "dpkg-divert --package zethro-setup --divert /etc/os-release.debian " ++
    "--rename /etc/os-release";
const divert_issue = "dpkg-divert --package zethro-setup --divert /etc/issue.debian " ++
    "--rename /etc/issue";

test "ST-18: os-release, issue and motd written, Debian's diverted, GRUB regenerated" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("dpkg-query -W", "1.0.1");
    try t.write("etc/os-release", "NAME=\"Debian GNU/Linux\"\nID=debian\n");
    try t.write("etc/issue", "Debian GNU/Linux 13 \\n \\l\n\n");
    try testing.expect(!try grub.check(&t.ctx));
    try grub.apply(&t.ctx);
    try testing.expect(t.fake.called(divert_os));
    try testing.expect(t.fake.called(divert_issue));
    try testing.expect(t.fake.called("update-grub"));
    const os = (try t.ctx.read(grub.os_release_path)).?;
    try testing.expect(std.mem.startsWith(u8, os, "# Managed by zethro-setup; rule ST-18;"));
    try testing.expect(std.mem.indexOf(u8, os, "\nID=zethro\n") != null);
    try testing.expect(std.mem.indexOf(u8, os, "\nVERSION_ID=\"1.0.1\"\n") != null);
    try testing.expectEqualStrings(
        "Zethro OS 1.0.1 (built on Debian 13) \\n \\l\n\n",
        (try t.ctx.read(grub.issue_path)).?,
    );
    try testing.expectEqualStrings(
        "Zethro OS 1.0.1 (built on Debian 13)\n",
        (try t.ctx.read(grub.motd_path)).?,
    );
    try t.fake.answer("dpkg-divert --listpackage", "zethro-setup\n");
    try testing.expect(try grub.check(&t.ctx));
}

test "ST-18: a new release rewrites the names" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("dpkg-query -W", "1.0.1");
    try t.fake.answer("dpkg-divert --listpackage", "zethro-setup\n");
    try grub.apply(&t.ctx);
    try testing.expect(try grub.check(&t.ctx));
    try t.fake.answer("dpkg-query -W", "1.0.2");
    try testing.expect(!try grub.check(&t.ctx));
}

test "ST-18: adduser.conf, Debian's diverted and Zethro's from it with DSHELL" {
    var t = try fake.Root.init();
    defer t.deinit();
    const debian = "# Default: DSHELL=/bin/bash\n#DSHELL=/bin/bash\nDHOME=/home\n";
    try t.write("etc/adduser.conf", debian);
    try t.write("etc/adduser.conf.debian", debian);
    try testing.expect(!try shell.adduserCurrent(&t.ctx));
    try shell.adduserApply(&t.ctx);
    try testing.expect(t.fake.called("dpkg-divert --package zethro-setup --divert " ++
        "/etc/adduser.conf.debian --rename /etc/adduser.conf"));
    const ours = (try t.ctx.read("etc/adduser.conf")).?;
    try testing.expect(std.mem.startsWith(u8, ours, "# Managed by zethro-setup; rule ST-18;"));
    try testing.expect(std.mem.endsWith(u8, ours, try identity.adduserConf(t.ctx.arena, debian)));
    try t.fake.answer("dpkg-divert --listpackage", "zethro-setup\n");
    try testing.expect(try shell.adduserCurrent(&t.ctx));
}

test "ZW-05: fastfetch's configuration carries the mark, in plain ASCII" {
    const f = shell.fastfetch;
    try testing.expectEqualStrings("etc/xdg/fastfetch/config.jsonc", f.path);
    try testing.expect(std.mem.indexOf(u8, f.body, "\"logo\"") != null);
    for (f.body) |b| try testing.expect(b < 0x80);
}

const efi_debian = "BootCurrent: 0003\nBootOrder: 0003,0001\nBoot0001* UiApp\tFv\n" ++
    "Boot0003* debian\tHD(1,GPT,48be76fc)/\\EFI\\debian\\shimx64.efi\n";

test "ST-18: on UEFI, an updated system gets the entry Zethro OS, debian removed" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.firmware = .uefi;
    try t.fake.answer("dpkg-query -W", "1.0.1");
    try t.fake.answer("dpkg-divert --listpackage", "zethro-setup\n");
    try t.fake.answer("efibootmgr", efi_debian);
    try t.fake.answer("findmnt", "/dev/vda1\n");
    try testing.expect(!try grub.check(&t.ctx));
    try grub.apply(&t.ctx);
    try testing.expect(t.fake.called("efibootmgr -q -c -d /dev/vda -p 1 -L Zethro OS -l " ++
        "\\EFI\\debian\\shimx64.efi"));
    try testing.expect(t.fake.called("efibootmgr -q -b 0003 -B"));
    try t.fake.answer("efibootmgr", "BootOrder: 0005,0001\nBoot0001* UiApp\tFv\n" ++
        "Boot0005* Zethro OS\tHD(1)\n");
    try testing.expect(try grub.check(&t.ctx));
}

test "ST-18: ghosts of BootOrder are not given to efibootmgr -o (D10.12 item 1)" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.firmware = .uefi;
    try t.fake.answer("dpkg-query -W", "1.0.1");
    try t.fake.answer("dpkg-divert --listpackage", "zethro-setup\n");
    try t.fake.answer("efibootmgr", "BootOrder: 2002,0001,2004,0004\nBoot0001* UiApp\tFv\n" ++
        "Boot0004* Zethro OS\tHD(1)\n");
    try grub.apply(&t.ctx);
    try testing.expect(t.fake.called("efibootmgr -q -o 0004,0001"));
    for (t.fake.calls.items) |c| {
        try testing.expect(std.mem.indexOf(u8, c, "2002") == null);
        try testing.expect(std.mem.indexOf(u8, c, "2004") == null);
    }
}

test "ST-18: a refused efibootmgr fails the step grub alone, as an error to the run (ST-17)" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.firmware = .uefi;
    try t.fake.answer("dpkg-query -W", "1.0.1");
    try t.fake.answer("dpkg-divert --listpackage", "zethro-setup\n");
    try t.fake.answer("efibootmgr", "BootOrder: 0001,0004\nBoot0001* UiApp\tFv\n" ++
        "Boot0004* Zethro OS\tHD(1)\n");
    try t.fake.refuse("efibootmgr -q -o", "efibootmgr: entry not found");
    try testing.expectError(error.CommandFailed, grub.apply(&t.ctx));
}

test "ST-18: on BIOS, no boot entry" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.firmware = .bios;
    try t.fake.answer("dpkg-query -W", "1.0.1");
    try t.fake.answer("dpkg-divert --listpackage", "zethro-setup\n");
    try grub.apply(&t.ctx);
    try testing.expect(!t.fake.called("efibootmgr"));
}
