// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Step 4 `shell` of 03-installer sec. 3 (05-shell-tools sec. 1, R-TOOL-01; ST-10): the
//! Zethro zsh configuration loaded by `/etc/zsh/zethro.zsh`, the skeleton `~/.zshrc` that
//! sources it, written also for each administrator who has none, zsh as the login shell of
//! the administrators and of new users (`DSHELL` of Zethro's `/etc/adduser.conf`, Debian's
//! diverted, ST-18), the Starship configuration, and fastfetch's (05 ZW-05); Starship itself
//! is step 3's (`upstream.zig`).
//!
//! Invariant: a user's own `~/.zshrc` is never touched once it exists.

const std = @import("std");
const step = @import("../step.zig");
const users = @import("../users.zig");
const editors = @import("editors.zig");
const identity = @import("../identity.zig");
const grub_identity = @import("grub_identity.zig");

pub const step_def: step.Step = .{ .name = "shell", .check = check, .apply = apply };

pub const zsh = "/usr/bin/zsh";
pub const adduser_conf = "etc/adduser.conf";

/// The managed zsh files of SH-01, the loader first, and the Starship configuration.
pub const managed = [_]step.Managed{
    zshFile("etc/zsh/zethro.zsh", "SH-01", @embedFile("conf_zsh_loader")),
    zshFile("etc/zsh/zshrc.d/zethro-10-shell.zsh", "R-TOOL-01", @embedFile("conf_zsh_shell")),
    zshFile("etc/zsh/zshrc.d/zethro-20-aliases.zsh", "SH-02", @embedFile("conf_zsh_aliases")),
    zshFile("etc/zsh/zshrc.d/zethro-30-prompt.zsh", "R-TOOL-01", @embedFile("conf_zsh_prompt")),
    zshFile("etc/zsh/zshrc.d/zethro-40-login.zsh", "R-SEC-03", @embedFile("conf_zsh_login")),
    zshFile(
        "etc/zsh/zshrc.d/zethro-90-highlighting.zsh",
        "R-TOOL-01",
        @embedFile("conf_zsh_highlighting"),
    ),
    .{
        .path = "etc/zethro/starship.toml",
        .rule = "R-TOOL-01",
        .body = step.body(@embedFile("conf_starship")),
    },
};

/// 05 ZW-05: fastfetch's configuration, JSON with comments, so a `.jsonc` name.
pub const fastfetch: step.Managed = .{
    .path = "etc/xdg/fastfetch/config.jsonc",
    .rule = "ZW-05",
    .body = step.body(@embedFile("conf_fastfetch")),
    .comment = .slashes,
};

/// The skeleton `~/.zshrc` (SH-01).
pub const skel = zshFile("etc/skel/.zshrc", "SH-01", @embedFile("conf_zsh_skel"));

fn zshFile(
    comptime path: []const u8,
    comptime rule: []const u8,
    comptime file: []const u8,
) step.Managed {
    return .{ .path = path, .rule = rule, .body = step.body(file), .validate = zshN };
}

fn zshN(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "zsh", "-n", candidate });
}

/// The `DSHELL` line of `/etc/adduser.conf`, the default shell of new users (05 sec. 1).
pub const dshell = "DSHELL=" ++ zsh;

/// Every file of the step outside the homes: the zsh files, the skeleton, the files of
/// 05 sec. 2 and 3 (ST-10, ST-13).
fn files(c: *step.Ctx) ![]const step.Managed {
    var out: std.ArrayList(step.Managed) = .empty;
    try out.appendSlice(c.arena, &(managed ++ skeleton ++ editors.system));
    try out.append(c.arena, fastfetch);
    try out.append(c.arena, editors.profile(c));
    return out.items;
}

/// The skeleton files an administrator who has none also gets (SH-01, ED-01, ED-02).
pub const skeleton = [_]step.Managed{skel} ++ editors.skel;

pub fn check(c: *step.Ctx) !bool {
    for (try files(c)) |m| if (!try step.current(c, m)) return false;
    if (!try adduserCurrent(c)) return false;
    for (try users.admins(c)) |a| {
        if (!std.mem.eql(u8, a.shell, zsh)) return false;
        for (skeleton) |m| if (try c.read(try editors.homeCopy(c, a, m)) == null) return false;
    }
    return true;
}

pub fn apply(c: *step.Ctx) !void {
    for (try files(c)) |m| if (!try step.current(c, m)) try step.install(c, m);
    if (!try adduserCurrent(c)) try adduserApply(c);
    for (try users.admins(c)) |a| {
        if (!std.mem.eql(u8, a.shell, zsh)) _ = try c.must(&.{ "usermod", "-s", zsh, a.name });
        for (skeleton) |m| try editors.copyHome(c, a, m);
    }
}

const adduser_abs = "/etc/adduser.conf";
const adduser_debian = "etc/adduser.conf.debian";

/// ST-18: Zethro's `adduser.conf`, Debian's diverted text with `DSHELL` set to zsh.
fn adduserFile(c: *step.Ctx) !?step.Managed {
    const debian = try c.read(adduser_debian) orelse return null;
    const body = try identity.adduserConf(c.arena, debian);
    return .{ .path = adduser_conf, .rule = "ST-18", .body = body };
}

/// True with Debian's file diverted and Zethro's written from it.
pub fn adduserCurrent(c: *step.Ctx) !bool {
    if (!try grub_identity.diverted(c, adduser_abs)) return false;
    const m = try adduserFile(c) orelse return false;
    return step.current(c, m);
}

/// Diverts Debian's file when it is not yet, then writes Zethro's from it.
pub fn adduserApply(c: *step.Ctx) !void {
    if (!try grub_identity.diverted(c, adduser_abs)) try grub_identity.divert(c, adduser_abs);
    const m = try adduserFile(c) orelse return error.NoAdduserConf;
    try step.install(c, m);
}

test {
    _ = @import("prompt_test.zig");
}

const testing = std.testing;
const fake = @import("../fake.zig");

const passwd_bash = "root:x:0:0:root:/root:/bin/bash\n" ++
    "tester:x:1000:1000:Test User:/home/tester:/bin/bash\n";
const passwd_zsh = "root:x:0:0:root:/root:/bin/bash\n" ++
    "tester:x:1000:1000:Test User:/home/tester:/usr/bin/zsh\n";

/// A stage-1 system: one administrator with bash, Debian's adduser.conf.
fn stage1(t: *fake.Root) !void {
    try t.write("etc/group", "sudo:x:27:tester\n");
    try t.write("etc/passwd", passwd_bash);
    try t.write("home/tester/.profile", "");
    try t.write(adduser_conf, "# /etc/adduser.conf\nDSHELL=/bin/bash\nDHOME=/home\n");
    // ST-18: Debian's file diverted already; `identity_steps_test.zig` tests the diversion.
    try t.write(adduser_debian, "# /etc/adduser.conf\nDSHELL=/bin/bash\nDHOME=/home\n");
    try t.fake.answer("dpkg-divert --listpackage", "zethro-setup\n");
    const done: step.Output = .{ .ok = true, .stdout = "", .stderr = "" };
    try t.fake.onCreating("usermod -s /usr/bin/zsh tester", done, .{
        .path = "etc/passwd",
        .data = passwd_zsh,
    });
    // The user's own copy of each staged skeleton file, which the fake stands for.
    for (skeleton) |m| {
        const rel = m.path["etc/skel/".len..];
        const a = t.ctx.arena;
        const cp = "runuser -u tester -- cp -n -- {s}/run/zethro-setup/skel/{s} ";
        try t.fake.onCreating(try std.fmt.allocPrint(a, cp, .{ t.ctx.root_path, rel }), done, .{
            .path = try std.fmt.allocPrint(a, "home/tester/{s}", .{rel}),
            .data = m.body,
        });
    }
}

test "managed files: the loader and the parts of SH-01, the Starship configuration" {
    var names: usize = 0;
    for (managed) |m| {
        if (std.mem.startsWith(u8, m.path, "etc/zsh/zshrc.d/zethro-")) names += 1;
        if (std.mem.endsWith(u8, m.path, ".zsh")) try testing.expect(m.validate != null);
    }
    try testing.expect(names >= 3);
    try testing.expectEqualStrings("etc/zsh/zethro.zsh", managed[0].path);
    try testing.expect(std.mem.indexOf(u8, skel.body, "source /etc/zsh/zethro.zsh") != null);
}

test "apply on a stage-1 system: files, shells, adduser; then check" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(t.fake.called("zsh -n "));
    try testing.expect(t.fake.called("usermod -s /usr/bin/zsh tester"));
    const conf = (try t.ctx.read(adduser_conf)).?;
    try testing.expect(std.mem.indexOf(u8, conf, "\n" ++ dshell ++ "\n") != null);
    try testing.expect(std.mem.indexOf(u8, conf, "DSHELL=/bin/bash") == null);
    try testing.expect(std.mem.indexOf(u8, conf, "DHOME=/home\n") != null);
    const rc = (try t.ctx.read("home/tester/.zshrc")).?;
    try testing.expect(std.mem.indexOf(u8, rc, "source /etc/zsh/zethro.zsh") != null);
    try testing.expect(try check(&t.ctx));
}

test "a user's own ~/.zshrc is left alone" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    try t.write("home/tester/.zshrc", "# mine\n");
    try apply(&t.ctx);
    try testing.expectEqualStrings("# mine\n", (try t.ctx.read("home/tester/.zshrc")).?);
}

test "an administrator gets nano's and micro's files, made as the user; own files stay" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    try t.write("home/tester/.nanorc", "# mine\n");
    try apply(&t.ctx);
    try testing.expectEqualStrings("# mine\n", (try t.ctx.read("home/tester/.nanorc")).?);
    const scheme = (try t.ctx.read("home/tester/.config/micro/colorschemes/zethro.micro")).?;
    try testing.expect(std.mem.startsWith(u8, scheme, "color-link") or scheme[0] == '#');
    try testing.expect(!std.mem.startsWith(u8, scheme, "# Managed by"));
    try testing.expect(t.fake.called("runuser -u tester -- mkdir -p "));
    // Root writes nothing in a home and changes no owner there: the copy is the user's.
    try testing.expect(t.fake.called("runuser -u tester -- cp -n -- "));
    try testing.expect(!t.fake.called("chown"));
    try testing.expect((try t.ctx.read("etc/profile.d/zethro.sh")) != null);
    try testing.expect((try t.ctx.read("etc/mc/skins/default.ini")) != null);
    try testing.expect(try check(&t.ctx));
}
