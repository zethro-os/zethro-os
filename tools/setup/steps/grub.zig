// SPDX-License-Identifier: BSD-2-Clause
//! Step `grub` (03-installer ST-07, ST-08), after `apt`: on UEFI, `/etc/grub.d/25_bli` is
//! set to mode 0644 through `dpkg-statoverride`, so `grub-mkconfig` skips it and Debian's
//! signed GRUB no longer asks for the `bli` module it lacks; the configuration is then
//! regenerated. The package's file is not edited (CF-04). Nothing happens on BIOS or when
//! the script is absent.

const std = @import("std");
const step = @import("../step.zig");

pub const script = "/etc/grub.d/25_bli";

pub const step_def: step.Step = .{ .name = "grub", .check = check, .apply = apply };

/// True on BIOS, without the script, or with the override in place.
pub fn check(c: *step.Ctx) !bool {
    if (c.firmware == .bios or try c.read(script[1..]) == null) return true;
    const out = try c.run(&.{ "dpkg-statoverride", "--list", script });
    if (!out.ok) return false;
    if (isOurs(std.mem.trimEnd(u8, out.stdout, "\n"))) return true;
    return error.ForeignOverride;
}

/// True for the override of ST-07: `root root 644 /etc/grub.d/25_bli`, the mode compared as
/// a number since dpkg prints it without a leading zero.
fn isOurs(line: []const u8) bool {
    var f = std.mem.tokenizeScalar(u8, line, ' ');
    const user = f.next() orelse return false;
    const group = f.next() orelse return false;
    const mode = std.fmt.parseUnsigned(u32, f.next() orelse return false, 8) catch return false;
    const path = f.next() orelse return false;
    return f.next() == null and std.mem.eql(u8, user, "root") and
        std.mem.eql(u8, group, "root") and mode == 0o644 and std.mem.eql(u8, path, script);
}

/// Adds the override, which also sets the mode, and regenerates the GRUB configuration.
pub fn apply(c: *step.Ctx) !void {
    _ = try c.must(&.{ "dpkg-statoverride", "--update", "--add", "root", "root", "0644", script });
    _ = try c.must(&.{"update-grub"});
}

const testing = std.testing;
const fake = @import("../fake.zig");

test "BIOS: nothing to do, no command" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.firmware = .bios;
    try t.write("etc/grub.d/25_bli", "#!/bin/sh\n");
    try testing.expect(try check(&t.ctx));
    try testing.expectEqual(@as(usize, 0), t.fake.calls.items.len);
}

test "UEFI without the script: nothing to do" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.firmware = .uefi;
    try testing.expect(try check(&t.ctx));
}

test "UEFI: the override is added and GRUB regenerated; then check holds" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.firmware = .uefi;
    try t.write("etc/grub.d/25_bli", "#!/bin/sh\n");
    try t.fake.on("dpkg-statoverride --list", .{ .ok = false, .stdout = "", .stderr = "" });
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    const add = "dpkg-statoverride --update --add root root 0644 /etc/grub.d/25_bli";
    try testing.expect(t.fake.called(add));
    try testing.expect(t.fake.called("update-grub"));
    try t.fake.on("dpkg-statoverride --list", .{
        .ok = true,
        // V, dpkg 1.22: the database keeps the mode in plain octal, without a leading zero.
        .stdout = "root root 644 /etc/grub.d/25_bli\n",
        .stderr = "",
    });
    try testing.expect(try check(&t.ctx));
}

test "UEFI: an override with another mode is not taken as done" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.firmware = .uefi;
    try t.write("etc/grub.d/25_bli", "#!/bin/sh\n");
    try t.fake.on("dpkg-statoverride --list", .{
        .ok = true,
        .stdout = "root root 755 /etc/grub.d/25_bli\n",
        .stderr = "",
    });
    try testing.expectError(error.ForeignOverride, check(&t.ctx));
}
