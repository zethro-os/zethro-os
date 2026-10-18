// SPDX-License-Identifier: BSD-2-Clause
//! Step 4 `shell` of 03-installer sec. 3 (05-shell-tools sec. 1, R-TOOL-01; ST-10): the
//! Zethro zsh configuration loaded by `/etc/zsh/zethro.zsh`, the skeleton `~/.zshrc` that
//! sources it, written also for each administrator who has none, zsh as the login shell of
//! the administrators and of new users (`DSHELL` of `/etc/adduser.conf`), and Starship under
//! `/opt/starship-<version>` behind the `/opt/starship` link, with `/usr/local/bin/starship`
//! (02-base UP-01, UP-04).
//!
//! Invariants: the Starship archive is unpacked only after its SHA-256 matched the pin
//! (SC-03), from the image's pool when it holds it, else downloaded with `curl` over HTTPS
//! from a host of `conf/upstream.zon`; the versioned directory takes its name by rename
//! after unpacking; links change by rename (ST-02). A user's own `~/.zshrc` is never
//! touched once it exists.

const std = @import("std");
const step = @import("../step.zig");
const users = @import("../users.zig");
const upstream = @import("../../upstream.zig");
const sha256 = @import("../../sha256.zig");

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
    if (!try starshipInstalled(c)) return false;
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
    if (!try starshipInstalled(c)) try installStarship(c);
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

fn pin(c: *step.Ctx) !upstream.Archive {
    return upstream.find(c.upstream, "starship") orelse error.NoStarshipPin;
}

/// `opt/starship-<version>`, the versioned directory.
fn versionedDir(c: *step.Ctx, a: upstream.Archive) ![]const u8 {
    return std.fmt.allocPrint(c.arena, "{s}-{s}", .{ a.path[1..], a.version });
}

fn starshipInstalled(c: *step.Ctx) !bool {
    const a = try pin(c);
    const dir = try versionedDir(c, a);
    const want = std.fs.path.basename(dir);
    if (!try linksTo(c, a.path[1..], want)) return false;
    if (!try linksTo(c, "usr/local/bin/starship", "/opt/starship/starship")) return false;
    const bin = try std.fmt.allocPrint(c.arena, "{s}/starship", .{dir});
    _ = c.root.statFile(c.io, bin, .{}) catch |err|
        return if (err == error.FileNotFound) false else err;
    return true;
}

fn linksTo(c: *step.Ctx, rel: []const u8, target: []const u8) !bool {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const n = c.root.readLink(c.io, rel, &buf) catch |err| switch (err) {
        error.FileNotFound, error.NotLink => return false,
        else => return err,
    };
    return std.mem.eql(u8, buf[0..n], target);
}

/// A link replaced by rename, so it is never missing (ST-02).
fn setLink(c: *step.Ctx, rel: []const u8, target: []const u8) !void {
    if (try linksTo(c, rel, target)) return;
    const dir = std.fs.path.dirname(rel) orelse ".";
    try c.root.createDirPath(c.io, dir);
    const name = std.fs.path.basename(rel);
    const tmp = try std.fmt.allocPrint(c.arena, "{s}/.{s}.zethro-new", .{ dir, name });
    c.root.deleteFile(c.io, tmp) catch |err| if (err != error.FileNotFound) return err;
    try c.root.symLink(c.io, target, tmp, .{});
    try std.Io.Dir.rename(c.root, tmp, c.root, rel, c.io);
}

/// UP-01, UP-04: the archive from the pool or by download, checked, unpacked beside its final
/// place, renamed into it, and the links set.
fn installStarship(c: *step.Ctx) !void {
    const a = try pin(c);
    const tarball = try fetchArchive(c, a);
    const dir = try versionedDir(c, a);
    const new = try std.fmt.allocPrint(c.arena, "opt/.{s}.new", .{std.fs.path.basename(dir)});
    try c.root.deleteTree(c.io, new);
    try c.root.createDirPath(c.io, new);
    const into = try c.abs(new);
    _ = try c.must(&.{ "tar", "-xzf", try c.abs(tarball), "-C", into, "--no-same-owner" });
    const bin = try std.fmt.allocPrint(c.arena, "{s}/starship", .{new});
    _ = try c.root.statFile(c.io, bin, .{});
    try c.root.deleteTree(c.io, dir);
    try std.Io.Dir.rename(c.root, new, c.root, dir, c.io);
    try setLink(c, a.path[1..], std.fs.path.basename(dir));
    try setLink(c, "usr/local/bin/starship", "/opt/starship/starship");
}

/// The archive's path below the root after its SHA-256 matched: the pool's copy, else a
/// download over HTTPS from the pinned URL (SC-03).
fn fetchArchive(c: *step.Ctx, a: upstream.Archive) ![]const u8 {
    var want: [32]u8 = undefined;
    _ = try std.fmt.hexToBytes(&want, a.sha256);
    const pooled = try std.fmt.allocPrint(c.arena, "var/lib/zethro/pool/{s}", .{a.file});
    if (sha256.matches(c.arena, c.io, c.root, pooled, want)) |same| {
        if (same) return pooled;
    } else |err| if (err != error.FileNotFound) return err;
    try c.root.createDirPath(c.io, "var/lib/zethro/upstream");
    const kept = try std.fmt.allocPrint(c.arena, "var/lib/zethro/upstream/{s}", .{a.file});
    const part = try std.fmt.allocPrint(c.arena, "{s}.part", .{kept});
    const link = try upstream.url(c.arena, a);
    const to = try c.abs(part);
    const got = try c.run(&.{
        "curl", "--proto", "=https", "--tlsv1.2", "-sS", "-f", "-L", "-o", to, link,
    });
    if (!got.ok) return error.UpstreamUnavailable;
    if (!try sha256.matches(c.arena, c.io, c.root, part, want)) {
        try c.root.deleteFile(c.io, part);
        return error.UpstreamChecksum;
    }
    try std.Io.Dir.rename(c.root, part, c.root, kept, c.io);
    return kept;
}

const testing = std.testing;
const fake = @import("../fake.zig");

/// A pin whose archive is the three bytes "abc".
const test_pin: upstream.Upstream = .{
    .hosts = &.{"github.com"},
    .archives = &.{.{
        .name = "starship",
        .version = "1.27.0",
        .url_dir = "https://github.com/starship/starship/releases/download/v1.27.0",
        .asset = "starship-x86_64-unknown-linux-musl.tar.gz",
        .sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        .file = "starship-1.27.0-x86_64-unknown-linux-musl.tar.gz",
        .path = "/opt/starship",
    }},
};

const archive = "starship-1.27.0-x86_64-unknown-linux-musl.tar.gz";
const passwd_bash = "root:x:0:0:root:/root:/bin/bash\n" ++
    "tester:x:1000:1000:Test User:/home/tester:/bin/bash\n";
const passwd_zsh = "root:x:0:0:root:/root:/bin/bash\n" ++
    "tester:x:1000:1000:Test User:/home/tester:/usr/bin/zsh\n";

/// A stage-1 system: one administrator with bash, Debian's adduser.conf, the pool archive.
fn stage1(t: *fake.Root) !void {
    t.ctx.upstream = test_pin;
    try t.write("etc/group", "sudo:x:27:tester\n");
    try t.write("etc/passwd", passwd_bash);
    try t.write("home/tester/.profile", "");
    try t.write(adduser_conf, "# /etc/adduser.conf\nDSHELL=/bin/bash\nDHOME=/home\n");
    try t.write("var/lib/zethro/pool/" ++ archive, "abc");
    try t.fake.onCreating("tar ", .{ .ok = true, .stdout = "", .stderr = "" }, .{
        .path = "opt/.starship-1.27.0.new/starship",
        .data = "binary",
    });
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

test "apply on a stage-1 system: files, shells, adduser, Starship from the pool; then check" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(t.fake.called("zsh -n "));
    try testing.expect(t.fake.called("usermod -s /usr/bin/zsh tester"));
    try testing.expect(t.fake.called("tar -xzf "));
    try testing.expect(!t.fake.called("curl"));
    const conf = (try t.ctx.read(adduser_conf)).?;
    try testing.expect(std.mem.indexOf(u8, conf, "\n" ++ dshell ++ "\n") != null);
    try testing.expect(std.mem.indexOf(u8, conf, "DSHELL=/bin/bash") == null);
    try testing.expect(std.mem.indexOf(u8, conf, "DHOME=/home\n") != null);
    const rc = (try t.ctx.read("home/tester/.zshrc")).?;
    try testing.expect(std.mem.indexOf(u8, rc, "source /etc/zsh/zethro.zsh") != null);
    var buf: [256]u8 = undefined;
    const n = try t.ctx.root.readLink(t.ctx.io, "opt/starship", &buf);
    try testing.expectEqualStrings("starship-1.27.0", buf[0..n]);
    const m = try t.ctx.root.readLink(t.ctx.io, "usr/local/bin/starship", &buf);
    try testing.expectEqualStrings("/opt/starship/starship", buf[0..m]);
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

test "without the pool, Starship is downloaded over HTTPS and checked before unpacking" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    try t.ctx.root.deleteFile(t.ctx.io, "var/lib/zethro/pool/" ++ archive);
    try t.fake.onCreating("curl ", .{ .ok = true, .stdout = "", .stderr = "" }, .{
        .path = "var/lib/zethro/upstream/" ++ archive ++ ".part",
        .data = "abc",
    });
    try apply(&t.ctx);
    try testing.expect(t.fake.called("curl --proto =https --tlsv1.2 -sS -f -L -o "));
    try testing.expect(t.fake.called("tar -xzf "));
}

test "an archive that does not match its pin is never unpacked" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    try t.write("var/lib/zethro/pool/" ++ archive, "abd");
    try t.fake.onCreating("curl ", .{ .ok = true, .stdout = "", .stderr = "" }, .{
        .path = "var/lib/zethro/upstream/" ++ archive ++ ".part",
        .data = "abd",
    });
    try testing.expectError(error.UpstreamChecksum, apply(&t.ctx));
    try testing.expect(!t.fake.called("tar "));
}

test "offline without the pool, the step stops; the next boot tries again (ST-05)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    try t.ctx.root.deleteFile(t.ctx.io, "var/lib/zethro/pool/" ++ archive);
    try t.fake.refuse("curl ", "Could not resolve host");
    try testing.expectError(error.UpstreamUnavailable, apply(&t.ctx));
    try testing.expect(!t.fake.called("tar "));
}
