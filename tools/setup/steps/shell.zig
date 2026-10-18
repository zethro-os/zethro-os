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

pub const step_def: step.Step = .{ .name = "shell", .check = check, .apply = apply };

pub const zsh = "/usr/bin/zsh";
pub const adduser_conf = "etc/adduser.conf";

/// The managed zsh files of SH-01 and the Starship configuration.
pub const managed = [_]step.Managed{.{ .path = "", .rule = "", .body = "" }};

/// The skeleton `~/.zshrc` (SH-01).
pub const skel: step.Managed = .{ .path = "etc/skel/.zshrc", .rule = "SH-01", .body = "" };

/// The `DSHELL` line of `/etc/adduser.conf`, the default shell of new users (05 sec. 1).
pub const dshell = "DSHELL=" ++ zsh;

pub fn check(c: *step.Ctx) !bool {
    _ = c;
    return error.NotImplemented;
}

pub fn apply(c: *step.Ctx) !void {
    _ = c;
    return error.NotImplemented;
}

const testing = std.testing;
const fake = @import("../fake.zig");

/// A pin whose archive is the three bytes "abc".
const test_pin: upstream.Upstream = .{
    .hosts = &.{"github.com"},
    .archives = &.{.{
        .name = "starship",
        .version = "1.26.0",
        .url_dir = "https://github.com/starship/starship/releases/download/v1.26.0",
        .asset = "starship-x86_64-unknown-linux-musl.tar.gz",
        .sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        .file = "starship-1.26.0-x86_64-unknown-linux-musl.tar.gz",
        .path = "/opt/starship",
    }},
};

const archive = "starship-1.26.0-x86_64-unknown-linux-musl.tar.gz";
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
        .path = "opt/.starship-1.26.0.new/starship",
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
    try testing.expectEqualStrings("starship-1.26.0", buf[0..n]);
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
