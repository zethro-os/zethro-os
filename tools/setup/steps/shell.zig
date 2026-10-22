// SPDX-License-Identifier: BSD-2-Clause
//! Step 4 `shell` of 03-installer sec. 3 (05-shell-tools sec. 1, R-TOOL-01; ST-10): the
//! Zethro zsh configuration loaded by `/etc/zsh/zethro.zsh`, the skeleton `~/.zshrc` that
//! sources it, written also for each administrator who has none, zsh as the login shell of
//! the administrators and of new users (`DSHELL` of `/etc/adduser.conf`), and the Starship
//! configuration; Starship itself is step 3's (`upstream.zig`).
//!
//! Invariant: a user's own `~/.zshrc` is never touched once it exists.

const std = @import("std");
const step = @import("../step.zig");
const users = @import("../users.zig");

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

pub fn check(c: *step.Ctx) !bool {
    for (managed) |m| if (!try step.current(c, m)) return false;
    if (!try step.current(c, skel)) return false;
    if (!hasLine(try c.read(adduser_conf) orelse "", dshell)) return false;
    for (try users.admins(c)) |a| {
        if (!std.mem.eql(u8, a.shell, zsh)) return false;
        if (try c.read(try zshrcOf(c, a)) == null) return false;
    }
    return true;
}

pub fn apply(c: *step.Ctx) !void {
    for (managed) |m| if (!try step.current(c, m)) try step.install(c, m);
    if (!try step.current(c, skel)) try step.install(c, skel);
    try setDshell(c);
    for (try users.admins(c)) |a| {
        if (!std.mem.eql(u8, a.shell, zsh)) _ = try c.must(&.{ "usermod", "-s", zsh, a.name });
        const rc = try zshrcOf(c, a);
        if (try c.read(rc) != null) continue;
        // SH-01: the administrator's own copy of the skeleton, without the managed header.
        try step.writeAtomic(c, rc, skel.body, 0o644, null);
        const owner = try std.fmt.allocPrint(c.arena, "{s}:", .{a.name});
        _ = try c.must(&.{ "chown", owner, try c.abs(rc) });
    }
}

fn zshrcOf(c: *step.Ctx, a: users.User) ![]const u8 {
    return std.fmt.allocPrint(c.arena, "{s}/.zshrc", .{a.home[1..]});
}

fn hasLine(text: []const u8, want: []const u8) bool {
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |line| if (std.mem.eql(u8, line, want)) return true;
    return false;
}

/// 05 sec. 1: the `DSHELL` line set to zsh, commented or not before; Debian's other lines
/// stay as they are.
fn setDshell(c: *step.Ctx) !void {
    const old = try c.read(adduser_conf) orelse "";
    if (hasLine(old, dshell)) return;
    var out: std.Io.Writer.Allocating = .init(c.arena);
    var replaced = false;
    var it = std.mem.splitScalar(u8, std.mem.trimEnd(u8, old, "\n"), '\n');
    while (it.next()) |line| {
        const is_dshell = std.mem.startsWith(u8, std.mem.trimStart(u8, line, "# "), "DSHELL=");
        if (is_dshell and !replaced) {
            try out.writer.print("{s}\n", .{dshell});
            replaced = true;
        } else try out.writer.print("{s}\n", .{line});
    }
    if (!replaced) try out.writer.print("{s}\n", .{dshell});
    try step.writeAtomic(c, adduser_conf, out.written(), 0o644, null);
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
    const done: step.Output = .{ .ok = true, .stdout = "", .stderr = "" };
    try t.fake.onCreating("usermod -s /usr/bin/zsh tester", done, .{
        .path = "etc/passwd",
        .data = passwd_zsh,
    });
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
