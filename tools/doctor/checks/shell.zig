// SPDX-License-Identifier: BSD-2-Clause
//! Doctor checks of the shell (05-shell-tools sec. 1, R-TOOL-01): zsh is the login shell of
//! every administrator and the default of new users; the managed zsh files and the skeleton
//! are in place; Starship is the pinned version behind its links; the plugins exist; and a
//! new interactive shell of the first administrator opens within the limit of SH-04 on a
//! machine of eight CPUs or more (T), and is reported as not measured below that.

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;

/// SH-04: the limit for a new interactive shell.
pub const limit_ms = 100;
/// SH-04: the 8-CPU matrix cell is where the limit is measured.
pub const min_cpus = 8;

/// The plugin files `zethro-shell.zsh` sources (V, file lists of the Debian 13 packages).
pub const plugins = [_][]const u8{
    "usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh",
    "usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh",
    "usr/share/doc/fzf/examples/key-bindings.zsh",
};

pub fn shell(c: *step.Ctx, r: *Report) !void {
    _ = c;
    _ = r;
    return error.NotImplemented;
}

const testing = std.testing;
const fake = @import("../../setup/fake.zig");
const shell_step = @import("../../setup/steps/shell.zig");

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

/// A finished shell step: the managed files, the administrator on zsh, the plugins, Starship.
fn finished(t: *fake.Root, cpus: []const u8) !void {
    t.ctx.upstream = .{ .hosts = &.{"github.com"}, .archives = &.{.{
        .name = "starship",
        .version = "1.26.0",
        .url_dir = "https://github.com/starship/starship/releases/download/v1.26.0",
        .asset = "starship-x86_64-unknown-linux-musl.tar.gz",
        .sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        .file = "starship-1.26.0-x86_64-unknown-linux-musl.tar.gz",
        .path = "/opt/starship",
    }} };
    for (shell_step.managed) |m| try step.install(&t.ctx, m);
    try step.install(&t.ctx, shell_step.skel);
    try t.write("etc/group", "sudo:x:27:tester\n");
    try t.write("etc/passwd", "tester:x:1000:1000::/home/tester:/usr/bin/zsh\n");
    try t.write("etc/adduser.conf", "DSHELL=/usr/bin/zsh\n");
    for (plugins) |p| try t.write(p, "");
    try t.write("opt/starship-1.26.0/starship", "");
    try t.ctx.root.symLink(t.ctx.io, "starship-1.26.0", "opt/starship", .{});
    try t.fake.answer("/usr/local/bin/starship --version", "starship 1.26.0\n");
    try t.fake.answer("nproc", cpus);
}

test "a finished shell passes; the start time is measured on eight CPUs" {
    var t = try fake.Root.init();
    defer t.deinit();
    try finished(t, "8\n");
    var r = report(t);
    try shell(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqual(@as(usize, 0), r.count(.skip));
    try testing.expect(t.fake.called("runuser -u tester -- /usr/bin/zsh -i -c exit"));
}

test "below eight CPUs the start time is reported as not measured" {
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
