// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Step 5 `network`, SSH part, as its own step (06-network sec. 5, R-NET-04, SS-01 to
//! SS-06; 03-installer ST-09): the server drop-in with the local file included first, the
//! client drop-in, the RSA host key removed, and the service reloaded; on the server edition
//! the sshd jail of fail2ban (07-security HD-13). Password login stays
//! on until an administrator, a member of `sudo`, has a public key (SS-02).
//!
//! Invariants: the server file takes effect only after `sshd -t` accepted the whole
//! configuration with it in front (ST-02); the RSA host key is removed only after the new
//! configuration, which names the remaining keys, is in place.

const std = @import("std");
const step = @import("../step.zig");

pub const server_path = "etc/ssh/sshd_config.d/10-zethro.conf";
pub const client_path = "etc/ssh/ssh_config.d/10-zethro.conf";
pub const rsa_key = "etc/ssh/ssh_host_rsa_key";
pub const check_dir = "run/zethro-setup";

const server_body = step.body(@embedFile("conf_sshd"));
const client_body = step.body(@embedFile("conf_ssh_client"));

pub const step_def: step.Step = .{ .name = "ssh", .check = check, .apply = apply };

/// True when a member of `sudo` has a key in `~/.ssh/authorized_keys` (SS-02).
pub fn adminHasKey(c: *step.Ctx) !bool {
    const group = try c.read("etc/group") orelse return false;
    const passwd = try c.read("etc/passwd") orelse return false;
    const members = field(group, "sudo", 3) orelse return false;
    var it = std.mem.splitScalar(u8, members, ',');
    while (it.next()) |user| {
        if (user.len == 0) continue;
        const home = field(passwd, user, 5) orelse continue;
        if (home.len < 2 or home[0] != '/' or std.mem.indexOf(u8, home, "..") != null) continue;
        const path = try std.fmt.allocPrint(c.arena, "{s}/.ssh/authorized_keys", .{home[1..]});
        const keys = try c.read(path) orelse continue;
        var lines = std.mem.splitScalar(u8, keys, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\r");
            if (line.len > 0 and line[0] != '#') return true;
        }
    }
    return false;
}

/// Field `index` (0-based, colon-separated) of the line of `text` whose first field is
/// `name`, as in `/etc/group` and `/etc/passwd`.
fn field(text: []const u8, name: []const u8, index: usize) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var f = std.mem.splitScalar(u8, line, ':');
        if (!std.mem.eql(u8, f.next() orelse continue, name)) continue;
        var i: usize = 1;
        while (f.next()) |v| : (i += 1) if (i == index) return v;
        return null;
    }
    return null;
}

/// The server file: the repository's settings and the password line of SS-02.
pub fn server(c: *step.Ctx) !step.Managed {
    const password = if (try adminHasKey(c)) "no" else "yes";
    return .{
        .path = server_path,
        .rule = "SS-01",
        .body = try std.fmt.allocPrint(
            c.arena,
            "{s}# SS-02: passwords off once an administrator has a key.\n" ++
                "PasswordAuthentication {s}\n",
            .{ server_body, password },
        ),
        .validate = sshdT,
    };
}

/// ST-02: `sshd -t` over the whole configuration with the candidate read first, as the
/// drop-in will be.
fn sshdT(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    const wrapper = check_dir ++ "/sshd-check.conf";
    try c.root.createDirPath(c.io, check_dir);
    const text = try std.fmt.allocPrint(
        c.arena,
        "Include {s}\nInclude {s}\n",
        .{ candidate, try c.abs("etc/ssh/sshd_config") },
    );
    try c.root.writeFile(c.io, .{ .sub_path = wrapper, .data = text });
    return c.arena.dupe([]const u8, &.{ "sshd", "-t", "-f", try c.abs(wrapper) });
}

pub const client: step.Managed = .{
    .path = client_path,
    .rule = "SS-03",
    .body = client_body,
    .validate = sshG,
};

fn sshG(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "ssh", "-G", "-F", candidate, "localhost" });
}

/// SS-06, 07-security HD-13: the server's jail limits. No validator for a lone jail file; a
/// unit test parses it (CF-02).
pub const jail: step.Managed = .{
    .path = "etc/fail2ban/jail.d/zethro.conf",
    .rule = "SS-06",
    .body = step.body(@embedFile("conf_fail2ban_jail")),
};

pub fn check(c: *step.Ctx) !bool {
    if (!try step.current(c, try server(c))) return false;
    if (c.edition == .server and !try step.current(c, jail)) return false;
    if (!try step.current(c, client)) return false;
    return try c.read(rsa_key) == null and try c.read(rsa_key ++ ".pub") == null;
}

pub fn apply(c: *step.Ctx) !void {
    try step.install(c, try server(c));
    try step.install(c, client);
    for ([_][]const u8{ rsa_key, rsa_key ++ ".pub" }) |p|
        c.root.deleteFile(c.io, p) catch |err| if (err != error.FileNotFound) return err;
    _ = try c.must(&.{ "systemctl", "try-reload-or-restart", "ssh.service" });
    if (c.edition == .server and !try step.current(c, jail)) {
        try step.install(c, jail);
        _ = try c.must(&.{ "systemctl", "try-reload-or-restart", "fail2ban.service" });
    }
}

const testing = std.testing;
const fake = @import("../fake.zig");

fn admin(t: *fake.Root, key: []const u8) !void {
    try t.write("etc/group", "root:x:0:\nsudo:x:27:tester\nusers:x:100:\n");
    try t.write("etc/passwd", "root:x:0:0:root:/root:/bin/bash\n" ++
        "tester:x:1000:1000:Test User:/home/tester:/bin/bash\n");
    try t.write("home/tester/.ssh/authorized_keys", key);
}

test "adminHasKey: a sudo member's key counts; an empty file does not" {
    var t = try fake.Root.init();
    defer t.deinit();
    try admin(t, "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA test\n");
    try testing.expect(try adminHasKey(&t.ctx));
    try admin(t, "\n# none\n");
    try testing.expect(!try adminHasKey(&t.ctx));
}

test "server file: local file first, then the settings of SS-01 to SS-05" {
    var t = try fake.Root.init();
    defer t.deinit();
    try admin(t, "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA test\n");
    const s = try server(&t.ctx);
    const text = try step.text(t.ctx.arena, s);
    const include = std.mem.indexOf(u8, text, "Include /etc/zethro/local/10-zethro.conf\n").?;
    for ([_][]const u8{
        "PermitRootLogin no\n",
        "PasswordAuthentication no\n",
        "KexAlgorithms sntrup761x25519-sha512,",
        "Ciphers chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes128-gcm@openssh.com\n",
        "HostKey /etc/ssh/ssh_host_ed25519_key\n",
        "HostKey /etc/ssh/ssh_host_ecdsa_key\n",
        "MaxAuthTries 3\n",
        "LoginGraceTime 30\n",
        "ClientAliveInterval 300\n",
        "ClientAliveCountMax 2\n",
        "TCPKeepAlive no\n",
        "MaxSessions 2\n",
        "X11Forwarding no\n",
        "AllowAgentForwarding no\n",
        "AllowTcpForwarding no\n",
        "AllowStreamLocalForwarding no\n",
        "LogLevel VERBOSE\n",
    }) |want| {
        const at = std.mem.indexOf(u8, text, want) orelse return error.Missing;
        try testing.expect(include < at);
    }
    try testing.expect(std.mem.indexOf(u8, text, "ssh_host_rsa") == null);
}

test "without an administrator key, password login stays on" {
    var t = try fake.Root.init();
    defer t.deinit();
    try admin(t, "");
    const text = try step.text(t.ctx.arena, try server(&t.ctx));
    try testing.expect(std.mem.indexOf(u8, text, "PasswordAuthentication yes\n") != null);
}

test "apply: validated with sshd -t, RSA key removed, service reloaded; then check holds" {
    var t = try fake.Root.init();
    defer t.deinit();
    try admin(t, "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA test\n");
    try t.write(rsa_key, "x");
    try t.write(rsa_key ++ ".pub", "x");
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(t.fake.called("sshd -t -f "));
    try testing.expect(t.fake.called("ssh -G -F "));
    try testing.expect(t.fake.called("systemctl try-reload-or-restart ssh.service"));
    try testing.expect(try t.ctx.read(rsa_key) == null);
    try testing.expect(try t.ctx.read(rsa_key ++ ".pub") == null);
    try testing.expect(try check(&t.ctx));
}

test "jail: the sshd limits of SS-06 in fail2ban's jail.d (07 HD-13)" {
    // CF-02: no validator for a lone jail file; this test parses it.
    try testing.expectEqualStrings("etc/fail2ban/jail.d/zethro.conf", jail.path);
    var section: []const u8 = "";
    var seen: usize = 0;
    var lines = std.mem.splitScalar(u8, jail.body, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        if (line[0] == '[') {
            section = line;
            continue;
        }
        try testing.expectEqualStrings("[sshd]", section);
        const eq = std.mem.indexOf(u8, line, " = ") orelse return error.NoAssignment;
        const want = [_][2][]const u8{
            .{ "maxretry", "5" }, .{ "findtime", "10m" }, .{ "bantime", "1h" },
        };
        for (want) |w| if (std.mem.eql(u8, line[0..eq], w[0])) {
            try testing.expectEqualStrings(w[1], line[eq + 3 ..]);
            seen += 1;
        };
    }
    try testing.expectEqual(@as(usize, 3), seen);
}

test "apply: the jail on the server, fail2ban reloaded; none on the desktop" {
    var t = try fake.Root.init();
    defer t.deinit();
    try admin(t, "");
    try apply(&t.ctx);
    try testing.expect(try t.ctx.read(jail.path) != null);
    try testing.expect(t.fake.called("systemctl try-reload-or-restart fail2ban.service"));
    try testing.expect(try check(&t.ctx));
    var d = try fake.Root.init();
    defer d.deinit();
    d.ctx.edition = .desktop;
    try admin(d, "");
    try apply(&d.ctx);
    try testing.expect(try d.ctx.read(jail.path) == null);
    try testing.expect(!d.fake.called("fail2ban"));
    try testing.expect(try check(&d.ctx));
}

test "a server file sshd rejects leaves the old one and the RSA key" {
    var t = try fake.Root.init();
    defer t.deinit();
    try admin(t, "");
    try t.write(rsa_key, "x");
    try t.fake.on("sshd -t", .{ .ok = false, .stdout = "", .stderr = "line 9: Bad option" });
    try testing.expectError(error.Invalid, apply(&t.ctx));
    try testing.expect(try t.ctx.read(server_path) == null);
    try testing.expect(try t.ctx.read(rsa_key) != null);
    try testing.expect(!t.fake.called("systemctl try-reload-or-restart"));
}
