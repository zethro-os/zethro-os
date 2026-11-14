// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The hardening part of step 6 `security` (07-security sec. 4, R-SEC-04; 03-installer
//! ST-14): one file per setting, the core limit line of `limits.conf` (HD-19), the `proc`
//! group and the two lines of `/etc/fstab` for
//! `/dev/shm` and `/proc` (HD-07), the faillock and umask profiles enabled through
//! `pam-auth-update` (HD-08), and the service masks of the edition. sysstat's debconf answer
//! is given by the `apt` step, before the package arrives (HD-12).
//!
//! The mounts of HD-07 and the `proc` group are in `mounts.zig`.
//!
//! Invariants: every file is replaced by rename after its validator accepted it (ST-02).

const std = @import("std");
const step = @import("../step.zig");
const mounts = @import("mounts.zig");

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

/// HD-19: Debian's file, kept, and the line at its end (STANDARD CF-04). `-` and not `hard`:
/// Lynis keeps the last `hard` line in directory order, and reads `-` lines apart from it.
pub const limits_conf = "etc/security/limits.conf";
pub const core_line = "*    -    core    0";

fn limitsCurrent(c: *step.Ctx) !bool {
    var lines = std.mem.splitScalar(u8, try c.read(limits_conf) orelse "", '\n');
    while (lines.next()) |line| if (std.mem.eql(u8, line, core_line)) return true;
    return false;
}

fn limitsApply(c: *step.Ctx) !void {
    const debian = try c.read(limits_conf) orelse "";
    const fmt = "{s}\n# 07-security HD-19: no core file for any login.\n" ++ core_line ++ "\n";
    const text = try std.fmt.allocPrint(c.arena, fmt, .{debian});
    try step.writeAtomic(c, limits_conf, text, 0o644, null);
}

/// Debian's file, which sysstat's maintainer script writes from `sysstat/enable` (HD-12).
pub const sysstat_default = "etc/default/sysstat";

/// A line `ENABLED="true"` in the text of `/etc/default/sysstat`.
pub fn sysstatEnabled(text: []const u8) bool {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| if (std.mem.eql(u8, line, "ENABLED=\"true\"")) return true;
    return false;
}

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
pub const masked_both = [_][]const u8{
    "rpcbind.service", "rpcbind.socket",          "nfs-common.service",
    // HD-18: zethro-update is the only updater; apt's own two timers never run.
    "apt-daily.timer", "apt-daily-upgrade.timer",
};
/// LY-07: units of the desktop that Debian enables at boot and the system starts on demand
/// instead: Blueman's mechanism, which D-Bus activates (`SystemdService=` of its bus file).
/// Disabled, never masked, so the activation still works.
pub const disabled = [_][]const u8{"blueman-mechanism.service"};
pub const masked_server = [_][]const u8{
    "avahi-daemon.service", "avahi-daemon.socket", "cups.service", "cups.socket", "cups.path",
    "bluetooth.service",
};

/// H-48: the failed state a mask of an active unit leaves, for apt's timers and their services.
const reset_apt = [_][]const u8{
    "systemctl",         "reset-failed",              "apt-daily.timer", "apt-daily-upgrade.timer",
    "apt-daily.service", "apt-daily-upgrade.service",
};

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

/// True when no unit of `disabled` is enabled (the server has none of them).
fn bluemanDisabled(c: *step.Ctx) !bool {
    if (c.edition == .server) return true;
    for (disabled) |u| {
        const out = try c.run(&.{ "systemctl", "is-enabled", u });
        if (std.mem.eql(u8, std.mem.trimEnd(u8, out.stdout, "\n"), "enabled")) return false;
    }
    return true;
}

fn disableBlueman(c: *step.Ctx) !void {
    if (c.edition == .server) return;
    for (disabled) |u| _ = try c.must(&.{ "systemctl", "disable", u });
}

pub fn check(c: *step.Ctx) !bool {
    for (files) |m| if (!try step.current(c, m)) return false;
    if (!try limitsCurrent(c)) return false;
    if (!try pamEnabled(c)) return false;
    if (!try mounts.check(c)) return false;
    for (masks(c)) |u| if (!try isMasked(c, u)) return false;
    return bluemanDisabled(c);
}

pub fn apply(c: *step.Ctx) !void {
    var sysctl_changed = false;
    for (files) |m| {
        if (try step.current(c, m)) continue;
        try step.install(c, m);
        sysctl_changed = sysctl_changed or std.mem.startsWith(u8, m.path, "etc/sysctl.d/");
    }
    if (sysctl_changed) _ = try c.must(&.{ "systemctl", "restart", "systemd-sysctl.service" });
    if (!try limitsCurrent(c)) try limitsApply(c);
    if (!try pamEnabled(c)) _ = try c.must(&pam_enable);
    try mounts.apply(c);
    for (masks(c)) |u| if (!try isMasked(c, u)) {
        _ = try c.run(&.{ "systemctl", "disable", "--now", u });
        _ = try c.must(&.{ "systemctl", "mask", "--now", u });
    };
    _ = try c.run(&reset_apt);
    if (!try bluemanDisabled(c)) try disableBlueman(c);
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
        // HD-17, D10.12: only errors reach the console.
        .{ "kernel.printk", "3 4 1 3" },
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

/// A server after stage 1: one administrator, Debian's fstab and PAM files.
pub fn stage1(t: *fake.Root) !void {
    t.ctx.edition = .server;
    try t.write("etc/group", "sudo:x:27:tester\n");
    try t.write("etc/passwd", "tester:x:1000:1000::/home/tester:/usr/bin/zsh\n");
    try t.write(mounts.fstab, "UUID=1 / ext4 errors=remount-ro 0 1\n");
    for (pam_lines) |l| try t.write(l[0], "# Debian\n");
    const ok: step.Output = .{ .ok = true, .stdout = "", .stderr = "" };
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
    try testing.expect(has((try t.ctx.read(mounts.fstab)).?, "hidepid=2,gid=996"));
    try testing.expect(t.fake.called("mount -o remount,nosuid,nodev,noexec /tmp"));
    try testing.expect(t.fake.called("mount -o remount,nosuid,nodev,noexec /dev/shm"));
    try testing.expect(t.fake.called("mount -o remount,hidepid=2,gid=996 /proc"));
    // HD-12: the apt step gives sysstat its answer; this step never reconfigures it.
    try testing.expect(!t.fake.called("dpkg-reconfigure"));
}

test "sysstatEnabled: the line Debian's maintainer script writes, nothing else" {
    try testing.expect(sysstatEnabled("# Debian\nENABLED=\"true\"\n"));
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
    try testing.expectEqualStrings(root, (try t.ctx.read(mounts.fstab)).?);
}

test "HD-18: apt's two timers are masked on both editions; the updater is zethro-update alone" {
    _ = @import("hardening_timers_test.zig");
    for ([_][]const u8{ "apt-daily.timer", "apt-daily-upgrade.timer" }) |u| {
        var n: usize = 0;
        for (masked_both) |m| n += @intFromBool(std.mem.eql(u8, m, u));
        try testing.expectEqual(@as(usize, 1), n);
    }
}

test "LY-07: Blueman's mechanism is disabled at boot on the desktop, left to its bus activation" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    try testing.expectEqualStrings("blueman-mechanism.service", disabled[0]);
    try t.fake.answer("systemctl is-enabled blueman-mechanism.service", "enabled\n");
    try testing.expect(!try bluemanDisabled(&t.ctx));
    try disableBlueman(&t.ctx);
    try testing.expect(t.fake.called("systemctl disable blueman-mechanism.service"));
    try testing.expect(!t.fake.called("systemctl mask blueman"));
    try t.fake.answer("systemctl is-enabled blueman-mechanism.service", "disabled\n");
    try testing.expect(try bluemanDisabled(&t.ctx));
    // The server has no Blueman: nothing to disable.
    t.ctx.edition = .server;
    try testing.expect(try bluemanDisabled(&t.ctx));
}

test "HD-19: the line ends Debian's limits.conf, once; the drop-in sorts after Debian's" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t);
    const debian = "# /etc/security/limits.conf\n# End of file\n";
    try t.write(limits_conf, debian);
    try testing.expect(!try limitsCurrent(&t.ctx));
    try apply(&t.ctx);
    const text = (try t.ctx.read(limits_conf)).?;
    try testing.expect(std.mem.startsWith(u8, text, debian));
    try testing.expect(std.mem.endsWith(u8, text, "\n" ++ core_line ++ "\n"));
    try testing.expect(try limitsCurrent(&t.ctx));
    try apply(&t.ctx);
    try testing.expectEqualStrings(text, (try t.ctx.read(limits_conf)).?);
    const name = std.fs.path.basename(files[4].path);
    try testing.expect(std.mem.order(u8, "10-coredump-debian.conf", name) == .lt);
    try testing.expect(std.mem.order(u8, name, "90-local-core.conf") == .lt);
}
