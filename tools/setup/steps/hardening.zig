// SPDX-License-Identifier: BSD-2-Clause
//! The hardening part of step 6 `security` (07-security sec. 4, R-SEC-04; 03-installer
//! ST-14): one file per setting, the `proc` group and the two lines of `/etc/fstab` for
//! `/dev/shm` and `/proc` (HD-07), the faillock and umask profiles enabled through
//! `pam-auth-update` (HD-08), and the service masks of the edition.
//!
//! Invariants: every file is replaced by rename after its validator accepted it (ST-02);
//! `/etc/fstab` keeps every line but the block this module writes, after the comment that
//! names HD-07; the mounts change at the next boot, never under a running system.

const std = @import("std");
const step = @import("../step.zig");
const users = @import("../users.zig");

pub const kernel: step.Managed = .{
    .path = "etc/sysctl.d/50-zethro-kernel.conf",
    .rule = "R-SEC-04",
    .body = step.body(@embedFile("conf_sysctl_kernel")),
};
pub const net: step.Managed = .{
    .path = "etc/sysctl.d/50-zethro-net.conf",
    .rule = "R-SEC-04",
    .body = step.body(@embedFile("conf_sysctl_net")),
};

/// The files of 07 sec. 4, each with its validator or a unit test below (CF-02).
pub const files = [_]step.Managed{
    kernel,
    net,
    .{
        .path = "etc/modprobe.d/zethro-blacklist.conf",
        .rule = "R-SEC-04",
        .body = step.body(@embedFile("conf_modprobe_blacklist")),
    },
    .{
        .path = "etc/systemd/coredump.conf.d/zethro.conf",
        .rule = "R-SEC-04",
        .body = step.body(@embedFile("conf_coredump")),
    },
    .{
        .path = "etc/security/limits.d/50-zethro-core.conf",
        .rule = "R-SEC-04",
        .body = step.body(@embedFile("conf_limits_core")),
    },
    .{
        .path = "etc/systemd/system/tmp.mount.d/zethro.conf",
        .rule = "HD-07",
        .body = step.body(@embedFile("conf_tmp_mount")),
    },
    .{
        .path = "etc/sudoers.d/10-zethro",
        .rule = "R-SEC-04",
        .body = step.body(@embedFile("conf_sudoers")),
        .mode = 0o440,
        .validate = visudo,
    },
    .{
        .path = "etc/security/pwquality.conf.d/50-zethro.conf",
        .rule = "R-SEC-04",
        .body = step.body(@embedFile("conf_pwquality")),
    },
} ++ profiles;

/// HD-08: the profiles Debian lacks, by the name `pam-auth-update` knows them under.
pub const profiles = [_]step.Managed{
    profile("zethro-faillock-preauth", @embedFile("conf_pam_faillock_preauth")),
    profile("zethro-faillock", @embedFile("conf_pam_faillock")),
    profile("zethro-umask", @embedFile("conf_pam_umask")),
};

fn profile(comptime name: []const u8, comptime file: []const u8) step.Managed {
    return .{ .path = "usr/share/pam-configs/" ++ name, .rule = "HD-08", .body = step.body(file) };
}

fn visudo(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "visudo", "-c", "-q", "-f", candidate });
}

/// HD-08: what each enabled profile leaves in `/etc/pam.d`, and the profile of
/// `libpam-pwquality`, which Debian enables when the package arrives.
pub const pam_lines = [_]struct { []const u8, []const u8 }{
    .{ "etc/pam.d/common-auth", "pam_faillock.so preauth" },
    .{ "etc/pam.d/common-auth", "pam_faillock.so authfail" },
    .{ "etc/pam.d/common-account", "pam_faillock.so" },
    .{ "etc/pam.d/common-session", "pam_umask.so umask=027" },
    .{ "etc/pam.d/common-password", "pam_pwquality.so" },
};
const pam_enable = [_][]const u8{
    "pam-auth-update", "--enable",     "pwquality", "zethro-faillock-preauth",
    "zethro-faillock", "zethro-umask",
};

/// 07 sec. 4 Services: masked on every edition, and on the server alone.
pub const masked_both = [_][]const u8{ "rpcbind.service", "rpcbind.socket", "nfs-common.service" };
pub const masked_server = [_][]const u8{
    "avahi-daemon.service", "avahi-daemon.socket", "cups.service", "cups.socket", "cups.path",
    "bluetooth.service",
};

pub const fstab = "etc/fstab";
/// HD-07: the comment that opens the block of `/etc/fstab` this module owns.
pub const fstab_mark = "# zethro-setup 07-security HD-07: /dev/shm and /proc; edit " ++
    "/etc/zethro/local/fstab instead";

/// The block for a `proc` group of ID `gid`.
pub fn fstabBlock(c: *step.Ctx, gid: u32) ![]const u8 {
    const lines = "{s}\n" ++
        "tmpfs /dev/shm tmpfs rw,nosuid,nodev,noexec,mode=1777 0 0\n" ++
        "proc /proc proc rw,nosuid,nodev,noexec,relatime,hidepid=2,gid={d} 0 0\n";
    return std.fmt.allocPrint(c.arena, lines, .{ fstab_mark, gid });
}

/// `text` without the HD-07 block, then the block for `gid`.
pub fn fstabText(c: *step.Ctx, text: []const u8, gid: u32) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(c.arena);
    var lines = std.mem.splitScalar(u8, std.mem.trimEnd(u8, text, "\n"), '\n');
    var skip: usize = 0;
    while (lines.next()) |line| {
        if (std.mem.eql(u8, line, fstab_mark)) {
            skip = 2;
            continue;
        }
        if (skip > 0) {
            skip -= 1;
            continue;
        }
        try out.writer.print("{s}\n", .{line});
    }
    try out.writer.writeAll(try fstabBlock(c, gid));
    return out.written();
}

fn findmnt(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "findmnt", "--verify", "--tab-file", candidate });
}

/// The ID of the group `proc`, or null.
pub fn procGid(c: *step.Ctx) !?u32 {
    const group = try c.read("etc/group") orelse return null;
    var lines = std.mem.splitScalar(u8, group, '\n');
    while (lines.next()) |line| {
        var f = std.mem.splitScalar(u8, line, ':');
        if (!std.mem.eql(u8, f.first(), "proc")) continue;
        _ = f.next();
        return std.fmt.parseUnsigned(u32, f.next() orelse return null, 10) catch null;
    }
    return null;
}

/// The members of `proc` that HD-07 asks for: the administrators and, on the desktop, polkit.
fn procMembers(c: *step.Ctx) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (try users.admins(c)) |a| try out.append(c.arena, a.name);
    if (c.edition == .desktop) try out.append(c.arena, "polkitd");
    return out.items;
}

fn inGroup(c: *step.Ctx, user: []const u8) !bool {
    const group = try c.read("etc/group") orelse return false;
    var lines = std.mem.splitScalar(u8, group, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "proc:")) continue;
        const members = line[std.mem.lastIndexOfScalar(u8, line, ':').? + 1 ..];
        var it = std.mem.splitScalar(u8, members, ',');
        while (it.next()) |m| if (std.mem.eql(u8, m, user)) return true;
    }
    return false;
}

/// ST-14: the options of HD-07 on the running system, so they hold before the next boot.
fn remount(c: *step.Ctx, gid: u32) !void {
    _ = try c.must(&.{ "mount", "-o", "remount,nosuid,nodev,noexec", "/tmp" });
    _ = try c.must(&.{ "mount", "-o", "remount,nosuid,nodev,noexec", "/dev/shm" });
    const proc = try std.fmt.allocPrint(c.arena, "remount,hidepid=2,gid={d}", .{gid});
    _ = try c.must(&.{ "mount", "-o", proc, "/proc" });
}

fn masks(c: *step.Ctx) []const []const u8 {
    return if (c.edition == .server) &(masked_both ++ masked_server) else &masked_both;
}

fn isMasked(c: *step.Ctx, unit: []const u8) !bool {
    const out = try c.run(&.{ "systemctl", "is-enabled", unit });
    return std.mem.eql(u8, std.mem.trimEnd(u8, out.stdout, "\n"), "masked");
}

fn pamEnabled(c: *step.Ctx) !bool {
    for (pam_lines) |l| {
        const text = try c.read(l[0]) orelse return false;
        if (std.mem.indexOf(u8, text, l[1]) == null) return false;
    }
    return true;
}

pub fn check(c: *step.Ctx) !bool {
    for (files) |m| if (!try step.current(c, m)) return false;
    if (!try pamEnabled(c)) return false;
    const gid = try procGid(c) orelse return false;
    for (try procMembers(c)) |u| if (!try inGroup(c, u)) return false;
    const have = try c.read(fstab) orelse "";
    if (!std.mem.eql(u8, have, try fstabText(c, have, gid))) return false;
    for (masks(c)) |u| if (!try isMasked(c, u)) return false;
    return true;
}

pub fn apply(c: *step.Ctx) !void {
    var sysctl_changed = false;
    for (files) |m| {
        if (try step.current(c, m)) continue;
        try step.install(c, m);
        sysctl_changed = sysctl_changed or std.mem.startsWith(u8, m.path, "etc/sysctl.d/");
    }
    if (sysctl_changed) _ = try c.must(&.{ "systemctl", "restart", "systemd-sysctl.service" });
    if (!try pamEnabled(c)) _ = try c.must(&pam_enable);
    if (try procGid(c) == null) _ = try c.must(&.{ "groupadd", "--system", "proc" });
    for (try procMembers(c)) |u| {
        if (!try inGroup(c, u)) _ = try c.must(&.{ "usermod", "--append", "--groups", "proc", u });
    }
    const gid = try procGid(c) orelse return error.NoProcGroup;
    const have = try c.read(fstab) orelse "";
    const want = try fstabText(c, have, gid);
    if (!std.mem.eql(u8, have, want)) {
        try step.writeAtomic(c, fstab, want, 0o644, findmnt);
        try remount(c, gid);
    }
    for (masks(c)) |u| if (!try isMasked(c, u)) {
        _ = try c.must(&.{ "systemctl", "mask", "--now", u });
    };
}

const testing = std.testing;
const fake = @import("../fake.zig");

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

/// `key = value` lines of a sysctl file.
fn sysctlValue(text: []const u8, key: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        if (std.mem.eql(u8, std.mem.trim(u8, line[0..eq], " "), key))
            return std.mem.trim(u8, line[eq + 1 ..], " ");
    }
    return null;
}

test "sysctl files: every key of 07 sec. 4 with its value, every line a key or a comment" {
    const want = [_][2][]const u8{
        .{ "kernel.kptr_restrict", "2" },      .{ "kernel.dmesg_restrict", "1" },
        .{ "kernel.yama.ptrace_scope", "1" },  .{ "kernel.unprivileged_bpf_disabled", "1" },
        .{ "net.core.bpf_jit_harden", "2" },   .{ "kernel.kexec_load_disabled", "1" },
        .{ "kernel.sysrq", "0" },              .{ "kernel.core_uses_pid", "1" },
        .{ "dev.tty.ldisc_autoload", "0" },    .{ "fs.protected_hardlinks", "1" },
        .{ "fs.protected_symlinks", "1" },     .{ "fs.protected_fifos", "2" },
        .{ "fs.protected_regular", "2" },      .{ "fs.suid_dumpable", "0" },
        .{ "kernel.randomize_va_space", "2" },
    };
    for (want) |w| try testing.expectEqualStrings(w[1], sysctlValue(kernel.body, w[0]).?);
    const nets = [_][2][]const u8{
        .{ "net.ipv4.conf.all.rp_filter", "1" },
        .{ "net.ipv4.conf.all.accept_redirects", "0" },
        .{ "net.ipv4.conf.all.send_redirects", "0" },
        .{ "net.ipv4.conf.all.accept_source_route", "0" },
        .{ "net.ipv4.conf.all.log_martians", "1" },
        .{ "net.ipv4.tcp_syncookies", "1" },
        .{ "net.ipv6.conf.all.accept_redirects", "0" },
    };
    for (nets) |w| try testing.expectEqualStrings(w[1], sysctlValue(net.body, w[0]).?);
    for ([_][]const u8{ kernel.body, net.body }) |b| {
        var lines = std.mem.splitScalar(u8, b, '\n');
        while (lines.next()) |l| try testing.expect(l.len == 0 or l[0] == '#' or has(l, " = "));
    }
}

test "blacklist: each module refused and blacklisted; core dumps, /tmp, sudo, pwquality" {
    const modules = [_][]const u8{
        "dccp",  "sctp", "rds",     "tipc", "cramfs",        "freevxfs",
        "jffs2", "hfs",  "hfsplus", "udf",  "firewire-ohci", "firewire-sbp2",
    };
    for (modules) |m| {
        const fmt = "\ninstall {s} /bin/false\nblacklist {s}\n";
        const line = try std.fmt.allocPrint(testing.allocator, fmt, .{ m, m });
        defer testing.allocator.free(line);
        try testing.expect(has(files[2].body, line));
    }
    try testing.expect(has(files[3].body, "[Coredump]\nStorage=none\n"));
    try testing.expect(has(files[4].body, "*    hard    core    0\n"));
    try testing.expect(has(files[5].body, "Options=mode=1777,strictatime,nosuid,nodev,noexec,"));
    const sudo = "Defaults timestamp_timeout=5, use_pty, logfile=/var/log/sudo.log, " ++
        "passwd_tries=3\n";
    try testing.expect(has(files[6].body, sudo));
    try testing.expectEqual(@as(std.posix.mode_t, 0o440), files[6].mode);
    try testing.expectEqualStrings("etc/sudoers.d/10-zethro", files[6].path);
    try testing.expect(has(files[7].body, "minlen = 12\n"));
    // HD-12: the answer debconf-set-selections reads; Debian's file is left to the package.
    try testing.expectEqualStrings("etc/zethro/debconf-selections", selections.path);
    try testing.expect(has(selections.body, "\nsysstat sysstat/enable boolean true\n"));
}

test "profiles: faillock before and after pam_unix, umask 027; pam-auth-update's fields" {
    const preauth = "Priority: 1024\nAuth-Type: Primary\nAuth:\n" ++
        "\trequisite\tpam_faillock.so preauth deny=5 unlock_time=600\n";
    try testing.expect(has(profiles[0].body, preauth));
    try testing.expect(has(profiles[1].body, "Priority: 0\n"));
    const authfail = "[default=die]\tpam_faillock.so authfail deny=5 unlock_time=600\n";
    try testing.expect(has(profiles[1].body, authfail));
    try testing.expect(has(profiles[1].body, "Account:\n\trequired\tpam_faillock.so\n"));
    try testing.expect(has(profiles[2].body, "Session:\n\toptional\tpam_umask.so umask=027\n"));
    for (profiles) |p|
        try testing.expect(has(p.body, "\nName: ") and has(p.body, "\nDefault: yes\n"));
}

test "fstab: the block replaces the old one, every other line stays" {
    var t = try fake.Root.init();
    defer t.deinit();
    const before = "UUID=1 / ext4 errors=remount-ro 0 1\n";
    const once = try fstabText(&t.ctx, before, 996);
    try testing.expect(std.mem.startsWith(u8, once, before ++ fstab_mark ++ "\n"));
    const proc = "\nproc /proc proc rw,nosuid,nodev,noexec,relatime,hidepid=2,gid=996 0 0\n";
    try testing.expect(has(once, proc));
    try testing.expect(has(once, "\ntmpfs /dev/shm tmpfs rw,nosuid,nodev,noexec,mode=1777 0 0\n"));
    try testing.expectEqualStrings(once, try fstabText(&t.ctx, once, 996));
    const moved = try fstabText(&t.ctx, once, 990);
    try testing.expect(has(moved, "gid=990") and !has(moved, "gid=996"));
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, moved, fstab_mark));
}

/// A server after stage 1: one administrator, Debian's fstab and PAM files.
fn stage1(t: *fake.Root) !void {
    t.ctx.edition = .server;
    try t.write("etc/group", "sudo:x:27:tester\n");
    try t.write("etc/passwd", "tester:x:1000:1000::/home/tester:/usr/bin/zsh\n");
    try t.write(fstab, "UUID=1 / ext4 errors=remount-ro 0 1\n");
    for (pam_lines) |l| try t.write(l[0], "# Debian\n");
    try t.write(sysstat_default, "ENABLED=\"false\"\n");
    const ok: step.Output = .{ .ok = true, .stdout = "", .stderr = "" };
    const enabled: fake.Creates = .{ .path = sysstat_default, .data = "ENABLED=\"true\"\n" };
    try t.fake.onCreating("dpkg-reconfigure --frontend noninteractive sysstat", ok, enabled);
    const added = "sudo:x:27:tester\nproc:x:996:\n";
    try t.fake.onCreating("groupadd --system proc", ok, .{ .path = "etc/group", .data = added });
    const joined = "sudo:x:27:tester\nproc:x:996:tester\n";
    const usermod = "usermod --append --groups proc tester";
    try t.fake.onCreating(usermod, ok, .{ .path = "etc/group", .data = joined });
    var pam: std.Io.Writer.Allocating = .init(t.ctx.arena);
    for (pam_lines) |l| try pam.writer.print("{s}\n", .{l[1]});
    const auth: fake.Creates = .{ .path = "etc/pam.d/common-auth", .data = pam.written() };
    try t.fake.onCreating("pam-auth-update", ok, auth);
}

test "apply on a server: files, sysctl reloaded, pam, the proc group, fstab, masks" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(t.fake.called("visudo -c -q -f "));
    try testing.expect(t.fake.called("systemctl restart systemd-sysctl.service"));
    const enable = "pam-auth-update --enable pwquality zethro-faillock-preauth " ++
        "zethro-faillock zethro-umask";
    try testing.expect(t.fake.called(enable));
    try testing.expect(t.fake.called("findmnt --verify --tab-file "));
    try testing.expect(t.fake.called("systemctl mask --now avahi-daemon.service"));
    try testing.expect(t.fake.called("systemctl mask --now rpcbind.socket"));
    try testing.expect(has((try t.ctx.read(fstab)).?, "hidepid=2,gid=996"));
    try testing.expect(t.fake.called("mount -o remount,nosuid,nodev,noexec /tmp"));
    try testing.expect(t.fake.called("mount -o remount,nosuid,nodev,noexec /dev/shm"));
    try testing.expect(t.fake.called("mount -o remount,hidepid=2,gid=996 /proc"));
    try testing.expect(t.fake.called("debconf-set-selections --checkonly "));
    try testing.expect(t.fake.called("debconf-set-selections /"));
    try testing.expect(t.fake.called("dpkg-reconfigure --frontend noninteractive sysstat"));
    try testing.expect(sysstatEnabled((try t.ctx.read(sysstat_default)).?));
}

test "sysstat already enabled: no second reconfiguration" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    try t.write(sysstat_default, "# Debian\nENABLED=\"true\"\n");
    try apply(&t.ctx);
    try testing.expect(!t.fake.called("dpkg-reconfigure"));
    try testing.expect(!sysstatEnabled("ENABLED=\"false\"\n"));
    try testing.expect(!sysstatEnabled("#ENABLED=\"true\"\n"));
}

test "the desktop keeps avahi, cups and bluetooth; polkit joins proc" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    t.ctx.edition = .desktop;
    try apply(&t.ctx);
    try testing.expect(!t.fake.called("systemctl mask --now avahi-daemon.service"));
    try testing.expect(t.fake.called("systemctl mask --now nfs-common.service"));
    try testing.expect(t.fake.called("usermod --append --groups proc polkitd"));
}

test "an fstab findmnt rejects stays as it was" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    try t.fake.refuse("findmnt", "parse error");
    try testing.expectError(error.Invalid, apply(&t.ctx));
    const root = "UUID=1 / ext4 errors=remount-ro 0 1\n";
    try testing.expectEqualStrings(root, (try t.ctx.read(fstab)).?);
}
