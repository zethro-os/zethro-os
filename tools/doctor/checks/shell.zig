// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Doctor checks of the shell (05-shell-tools sec. 1, R-TOOL-01): zsh is the login shell of
//! every administrator and the default of new users; the managed zsh files and the skeleton
//! are in place; Starship is the pinned version behind its links; the plugins exist; and a
//! new interactive shell of the first administrator opens within the limit of SH-04 on a
//! machine of eight CPUs or more (T), and is reported as not measured below that.

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;
const shell_step = @import("../../setup/steps/shell.zig");
const users = @import("../../setup/users.zig");
const upstream = @import("../../upstream.zig");

/// SH-04: the limit for a new interactive shell.
pub const limit_ms = 100;
/// SH-04: the 4-CPU matrix cells, both quick cells among them, are where it is measured.
pub const min_cpus = 4;

/// The plugin files `zethro-shell.zsh` sources (V, file lists of the Debian 13 packages).
pub const plugins = [_][]const u8{
    "usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh",
    "usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh",
    "usr/share/doc/fzf/examples/key-bindings.zsh",
};

pub fn shell(c: *step.Ctx, r: *Report) !void {
    const id = "R-TOOL-01";
    const before = r.count(.fail);
    const admins = try users.admins(c);
    if (admins.len == 0) try r.add(.fail, id, "no administrator", .{});
    for (admins) |a| if (!std.mem.eql(u8, a.shell, shell_step.zsh))
        try r.add(.fail, id, "{s} logs in with {s}, not zsh", .{ a.name, a.shell });
    const conf = try c.read(shell_step.adduser_conf) orelse "";
    if (std.mem.indexOf(u8, conf, "\n" ++ shell_step.dshell ++ "\n") == null and
        !std.mem.startsWith(u8, conf, shell_step.dshell ++ "\n"))
        try r.add(.fail, id, "new users do not get zsh (DSHELL)", .{});
    for (shell_step.managed ++ [_]step.Managed{shell_step.skel}) |m| if (!try step.current(c, m))
        try r.add(.fail, id, "/{s} differs from 05-shell-tools", .{m.path});
    for (plugins) |p| {
        _ = c.root.statFile(c.io, p, .{}) catch |err| switch (err) {
            error.FileNotFound => try r.add(.fail, id, "/{s} missing", .{p}),
            else => return err,
        };
    }
    try starship(c, r);
    if (r.count(.fail) == before) try r.add(.ok, id, "zsh with the Zethro configuration", .{});
    if (admins.len > 0) try startTime(c, r, admins[0]);
}

fn starship(c: *step.Ctx, r: *Report) !void {
    const pin = upstream.find(c.upstream, "starship") orelse
        return r.add(.fail, "R-TOOL-01", "no Starship pin", .{});
    const out = try c.run(&.{ "/usr/local/bin/starship", "--version" });
    const first = std.mem.sliceTo(out.stdout, '\n');
    const want = try std.fmt.allocPrint(c.arena, "starship {s}", .{pin.version});
    if (!out.ok or !std.mem.eql(u8, first, want))
        try r.add(.fail, "R-TOOL-01", "Starship is not {s}", .{pin.version});
}

/// SH-04 (T): a new interactive shell of `admin` within the limit, on eight CPUs or more.
/// The time stays in the session; the line says only whether the limit held.
fn startTime(c: *step.Ctx, r: *Report, admin: users.User) !void {
    const id = "R-TOOL-01";
    const nproc = try c.must(&.{"nproc"});
    const cpus = std.fmt.parseUnsigned(u32, std.mem.trim(u8, nproc.stdout, " \n"), 10) catch 0;
    if (cpus < min_cpus)
        return r.add(.skip, id, "shell start not measured below {d} CPUs (SH-04)", .{min_cpus});
    const argv = [_][]const u8{
        "runuser", "-u", admin.name, "--", shell_step.zsh, "-i", "-c", "exit",
    };
    // The first shell of a user builds zsh's completion dump; SH-04 is about a new shell after
    // that, so one start warms the cache and the second is measured.
    _ = try c.run(&argv);
    const start = std.Io.Timestamp.now(c.io, .awake);
    const out = try c.run(&argv);
    const elapsed = start.durationTo(std.Io.Timestamp.now(c.io, .awake)).toMilliseconds();
    if (!out.ok) return r.add(.fail, id, "a new shell of {s} fails", .{admin.name});
    if (elapsed > limit_ms)
        return r.add(.fail, id, "a new shell opens over the limit of SH-04", .{});
    try r.add(.ok, id, "a new shell opens within the limit of SH-04", .{});
}

const testing = std.testing;
const fake = @import("../../setup/fake.zig");

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

/// A finished shell step: the managed files, the administrator on zsh, the plugins, Starship.
fn finished(t: *fake.Root, cpus: []const u8) !void {
    t.ctx.upstream = .{ .hosts = &.{"github.com"}, .archives = &.{.{
        .name = "starship",
        .version = "1.27.0",
        .url_dir = "https://github.com/starship/starship/releases/download/v1.27.0",
        .asset = "starship-x86_64-unknown-linux-musl.tar.gz",
        .sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        .file = "starship-1.27.0-x86_64-unknown-linux-musl.tar.gz",
        .path = "/opt/starship",
        .edition = .both,
        .strip = 0,
        .program = "starship",
    }} };
    for (shell_step.managed) |m| try step.install(&t.ctx, m);
    try step.install(&t.ctx, shell_step.skel);
    try t.write("etc/group", "sudo:x:27:tester\n");
    try t.write("etc/passwd", "tester:x:1000:1000::/home/tester:/usr/bin/zsh\n");
    try t.write("etc/adduser.conf", "DSHELL=/usr/bin/zsh\n");
    for (plugins) |p| try t.write(p, "");
    try t.write("opt/starship-1.27.0/starship", "");
    try t.ctx.root.symLink(t.ctx.io, "starship-1.27.0", "opt/starship", .{});
    try t.fake.answer("/usr/local/bin/starship --version", "starship 1.27.0\n");
    try t.fake.answer("nproc", cpus);
}

test "a finished shell passes; the start time is measured on four CPUs (SH-04, D06.2)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try finished(t, "4\n");
    var r = report(t);
    try shell(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqual(@as(usize, 0), r.count(.skip));
    // SH-04: one start warms the completion cache, the second is measured.
    var starts: usize = 0;
    for (t.fake.calls.items) |call| {
        const start = "runuser -u tester -- /usr/bin/zsh -i -c exit";
        starts += @intFromBool(std.mem.eql(u8, call, start));
    }
    try testing.expectEqual(@as(usize, 2), starts);
}

test "below four CPUs the start time is reported as not measured" {
    var t = try fake.Root.init();
    defer t.deinit();
    try finished(t, "2\n");
    var r = report(t);
    try shell(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.skip));
    try testing.expect(!t.fake.called("runuser"));
}

test "bash as an administrator's shell, a missing plugin, another Starship: each fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try finished(t, "2\n");
    try t.write("etc/passwd", "tester:x:1000:1000::/home/tester:/bin/bash\n");
    try t.ctx.root.deleteFile(t.ctx.io, plugins[0]);
    try t.fake.answer("/usr/local/bin/starship --version", "starship 1.25.0\n");
    var r = report(t);
    try shell(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 3), r.count(.fail));
}
