// SPDX-License-Identifier: BSD-2-Clause
//! The boot part of step 7 `desktop` (03-installer ST-15; 04-desktop sec. 1 Boot, sec. 2.1,
//! BT-03): the GRUB drop-in with the timeout, the theme and `splash`; the GRUB theme of
//! `zethro-theme` copied to `/boot`, where GRUB reads it before any encrypted volume is open;
//! Plymouth's theme named by Debian's alternative `default.plymouth`. When any of them
//! changed, the initramfs and the GRUB configuration are written again.
//!
//! Invariants: the drop-in reaches its place by the validated rename of ST-02 (`sh -n`, as
//! update-grub sources it); each theme file is copied whole, byte for byte, by the same rename;
//! Debian's `/etc/default/grub` and `/etc/plymouth/plymouthd.conf` are never written (CF-04).

const std = @import("std");
const step = @import("../step.zig");

pub const dropin: step.Managed = .{
    .path = "etc/default/grub.d/zethro.cfg",
    .rule = "ST-15",
    .body = step.body(@embedFile("conf_grub_dropin")),
    .validate = shN,
};

/// BT-03: the GRUB theme in the package, and where GRUB reads it.
pub const theme_source = "usr/share/zethro/theme/grub";
pub const theme_target = "boot/grub/themes/zethro";
pub const theme_files = [_][]const u8{ "theme.txt", "background.png", "select_c.png", "mark.png" };
/// BT-02: GRUB's font, copied when the package carries it, which a build from the pool does.
pub const theme_font = "dejavu-sans-16.pf2";
/// BT-03: the Plymouth theme Debian's alternative names.
pub const plymouth_link = "/usr/share/plymouth/themes/default.plymouth";
pub const plymouth_theme = "/usr/share/plymouth/themes/zethro/zethro.plymouth";

fn shN(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "sh", "-n", candidate });
}

fn join(c: *step.Ctx, dir: []const u8, name: []const u8) ![]const u8 {
    return std.fmt.allocPrint(c.arena, "{s}/{s}", .{ dir, name });
}

/// True when the theme file `name` in `/boot` equals the package's.
pub fn themeCurrent(c: *step.Ctx, name: []const u8) !bool {
    const want = try c.read(try join(c, theme_source, name)) orelse return error.ThemeMissing;
    const have = try c.read(try join(c, theme_target, name)) orelse return false;
    return std.mem.eql(u8, want, have);
}

/// True when `default.plymouth` names Zethro's theme.
pub fn plymouthCurrent(c: *step.Ctx) !bool {
    const out = try c.run(&.{ "update-alternatives", "--query", "default.plymouth" });
    if (!out.ok) return false;
    var it = std.mem.splitScalar(u8, out.stdout, '\n');
    while (it.next()) |line| {
        if (std.mem.startsWith(u8, line, "Value: "))
            return std.mem.eql(u8, line["Value: ".len..], plymouth_theme);
    }
    return false;
}

/// True when the package carries GRUB's font and `/boot` does not hold the same.
pub fn fontStale(c: *step.Ctx) !bool {
    const want = try c.read(try join(c, theme_source, theme_font)) orelse return false;
    const have = try c.read(try join(c, theme_target, theme_font)) orelse return true;
    return !std.mem.eql(u8, want, have);
}

pub fn check(c: *step.Ctx) !bool {
    if (!try step.current(c, dropin)) return false;
    for (theme_files) |f| if (!try themeCurrent(c, f)) return false;
    if (try fontStale(c)) return false;
    return plymouthCurrent(c);
}

pub fn apply(c: *step.Ctx) !void {
    var changed = false;
    if (!try step.current(c, dropin)) {
        try step.install(c, dropin);
        changed = true;
    }
    for (theme_files) |f| if (!try themeCurrent(c, f)) {
        const data = (try c.read(try join(c, theme_source, f))).?;
        try step.writeAtomic(c, try join(c, theme_target, f), data, 0o644, null);
        changed = true;
    };
    // Before update-grub, whose 00_header loads every .pf2 of the theme's directory.
    if (try fontStale(c)) {
        const data = (try c.read(try join(c, theme_source, theme_font))).?;
        try step.writeAtomic(c, try join(c, theme_target, theme_font), data, 0o644, null);
        changed = true;
    }
    if (!try plymouthCurrent(c)) {
        _ = try c.must(&.{
            "update-alternatives", "--install",    plymouth_link,
            "default.plymouth",    plymouth_theme, "150",
        });
        _ = try c.must(&.{ "update-alternatives", "--set", "default.plymouth", plymouth_theme });
        changed = true;
    }
    if (!changed) return;
    _ = try c.must(&.{ "update-initramfs", "-u" });
    _ = try c.must(&.{"update-grub"});
}

const testing = std.testing;
const fake = @import("../fake.zig");

fn withTheme(t: *fake.Root) !void {
    for (theme_files) |f| try t.write(try join(&t.ctx, theme_source, f), f);
}

test "the drop-in: 3 s, the theme in /boot, quiet splash; Debian's file untouched" {
    const b = dropin.body;
    try testing.expect(std.mem.indexOf(u8, b, "GRUB_TIMEOUT=3\n") != null);
    try testing.expect(
        std.mem.indexOf(u8, b, "GRUB_THEME=/" ++ theme_target ++ "/theme.txt\n") != null,
    );
    try testing.expect(
        std.mem.indexOf(u8, b, "GRUB_CMDLINE_LINUX_DEFAULT=\"quiet splash\"\n") != null,
    );
    try testing.expectEqualStrings("etc/default/grub.d/zethro.cfg", dropin.path);
}

test "apply: drop-in, theme, alternative, then the initramfs and GRUB; then in place" {
    var t = try fake.Root.init();
    defer t.deinit();
    try withTheme(t);
    try t.write("etc/default/grub", "GRUB_TIMEOUT=5\n");
    try t.fake.answer("update-alternatives --query default.plymouth", "Value: none\n");
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(try step.current(&t.ctx, dropin));
    for (theme_files) |f| try testing.expect(try themeCurrent(&t.ctx, f));
    try testing.expect(t.fake.called("sh -n "));
    try testing.expect(t.fake.called("update-alternatives --install " ++ plymouth_link ++
        " default.plymouth " ++ plymouth_theme ++ " 150"));
    try testing.expect(t.fake.called("update-alternatives --set default.plymouth"));
    try testing.expect(t.fake.called("update-initramfs -u"));
    try testing.expect(t.fake.called("update-grub"));
    try testing.expectEqualStrings("GRUB_TIMEOUT=5\n", (try t.ctx.read("etc/default/grub")).?);
    try t.fake.answer(
        "update-alternatives --query default.plymouth",
        "Value: " ++ plymouth_theme ++ "\n",
    );
    try testing.expect(try check(&t.ctx));
}

test "apply with everything in place rebuilds nothing; a changed theme file is copied again" {
    var t = try fake.Root.init();
    defer t.deinit();
    try withTheme(t);
    for (theme_files) |f| try t.write(try join(&t.ctx, theme_target, f), f);
    try step.install(&t.ctx, dropin);
    try t.fake.answer(
        "update-alternatives --query default.plymouth",
        "Value: " ++ plymouth_theme ++ "\n",
    );
    try apply(&t.ctx);
    try testing.expect(!t.fake.called("update-grub"));
    try t.write(theme_source ++ "/theme.txt", "new\n");
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expectEqualStrings("new\n", (try t.ctx.read(theme_target ++ "/theme.txt")).?);
    try testing.expect(t.fake.called("update-grub"));
}

test "GRUB's font: copied when the package has it, and again when it changed (BT-02)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try withTheme(t);
    for (theme_files) |f| try t.write(try join(&t.ctx, theme_target, f), f);
    try step.install(&t.ctx, dropin);
    try t.fake.answer(
        "update-alternatives --query default.plymouth",
        "Value: " ++ plymouth_theme ++ "\n",
    );
    try testing.expect(try check(&t.ctx));
    try t.write(theme_source ++ "/" ++ theme_font, "PFF2 font\n");
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    const copied = (try t.ctx.read(theme_target ++ "/" ++ theme_font)).?;
    try testing.expectEqualStrings("PFF2 font\n", copied);
    try testing.expect(try check(&t.ctx));
}

test "a missing package theme is an error, not a silent skip" {
    var t = try fake.Root.init();
    defer t.deinit();
    try step.install(&t.ctx, dropin);
    try testing.expectError(error.ThemeMissing, check(&t.ctx));
}
