// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Doctor checks of 07-security sec. 4: AppArmor enabled, no profile in complain mode but
//! those Debian ships in complain mode (sec. 4.1),
//! Debian's Firefox profile loaded on the desktop (R-SEC-02, HD-09); and every hardening
//! setting read back from the running system, not from its file (R-SEC-04, HD-01, HD-06):
//! each sysctl key by `sysctl -n`, each blacklisted module refused by `modprobe -n`, the
//! files unchanged, the mount options of `/tmp`, `/dev/shm` and `/proc`, the PAM lines, the
//! masks, accounting by acct and sysstat (HD-12), and on UEFI the Secure Boot state (HD-10).

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;
const hardening = @import("../../setup/steps/hardening.zig");

/// 07-security sec. 4.1: the profiles Debian's `apparmor` 4.1.0-1 ships in complain mode
/// (V, `flags=(complain)` in its files; E, D05.1); R-SEC-02 allows these alone.
pub const debian_complain = [_][]const u8{
    "Xorg",                "plasmashell",          "plasmashell//QtWebEngineProcess",
    "sbuild",              "sbuild-abort",         "sbuild-adduser",
    "sbuild-apt",          "sbuild-checkpackages", "sbuild-clean",
    "sbuild-createchroot", "sbuild-destroychroot", "sbuild-distupgrade",
    "sbuild-hold",         "sbuild-shell",         "sbuild-unhold",
    "sbuild-update",       "sbuild-upgrade",       "transmission-cli",
    "transmission-daemon", "transmission-gtk",     "transmission-qt",
    "unix-chkpwd",         "unprivileged_userns",
};

fn shippedInComplain(name: []const u8) bool {
    for (debian_complain) |d| if (std.mem.eql(u8, d, name)) return true;
    return false;
}

pub fn apparmor(c: *step.Ctx, r: *Report) !void {
    const id = "R-SEC-02";
    const enabled = try c.run(&.{"aa-enabled"});
    if (!enabled.ok or !std.mem.startsWith(u8, enabled.stdout, "Yes"))
        return r.add(.fail, id, "AppArmor is not enabled", .{});
    const out = try c.must(&.{ "aa-status", "--json" });
    const parsed = std.json.parseFromSliceLeaky(std.json.Value, c.arena, out.stdout, .{}) catch
        return r.add(.fail, id, "aa-status --json does not parse", .{});
    const profiles = switch (parsed) {
        .object => |o| o.get("profiles") orelse return r.add(.fail, id, "no profiles", .{}),
        else => return r.add(.fail, id, "aa-status --json is no object", .{}),
    };
    if (profiles != .object) return r.add(.fail, id, "aa-status profiles are no object", .{});
    const before = r.count(.fail);
    var enforce: usize = 0;
    var shipped: usize = 0;
    var it = profiles.object.iterator();
    while (it.next()) |e| {
        const m = if (e.value_ptr.* == .string) e.value_ptr.string else "";
        if (std.mem.eql(u8, m, "enforce")) enforce += 1;
        if (!std.mem.eql(u8, m, "complain")) continue;
        if (shippedInComplain(e.key_ptr.*)) {
            shipped += 1;
        } else try r.add(.fail, id, "{s} in complain mode", .{e.key_ptr.*});
    }
    if (c.edition == .desktop and profiles.object.get("firefox") == null)
        try r.add(.fail, id, "Debian's firefox profile is not loaded", .{});
    if (enforce == 0) try r.add(.fail, id, "no profile enforced", .{});
    if (r.count(.fail) == before)
        try if (shipped == 0)
            r.add(.ok, id, "{d} profiles enforced, none in complain", .{enforce})
        else
            r.add(.ok, id, "{d} profiles enforced; {d} in complain as Debian ships them", .{
                enforce, shipped,
            });
}

pub fn settings(c: *step.Ctx, r: *Report) !void {
    const id = "R-SEC-04";
    const before = r.count(.fail);
    for ([_][]const u8{ hardening.kernel.body, hardening.net.body }) |body| try sysctl(c, r, body);
    try modules(c, r);
    for (hardening.files) |m| if (!try step.current(c, m))
        try r.add(.fail, id, "/{s} differs from 07-security", .{m.path});
    try mounts(c, r);
    for (hardening.pam_lines) |l| {
        const text = try c.read(l[0]) orelse "";
        if (std.mem.indexOf(u8, text, l[1]) == null)
            try r.add(.fail, id, "/{s} lacks {s}", .{ l[0], l[1] });
    }
    const units = if (c.edition == .server)
        &(hardening.masked_both ++ hardening.masked_server)
    else
        &hardening.masked_both;
    for (units) |u| {
        const out = try c.run(&.{ "systemctl", "is-enabled", u });
        if (!std.mem.eql(u8, std.mem.trimEnd(u8, out.stdout, "\n"), "masked"))
            try r.add(.fail, id, "{s} is not masked", .{u});
    }
    try blueman(c, r);
    const timer = try c.run(&.{ "systemctl", "is-enabled", "sysstat-collect.timer" });
    if (!hardening.sysstatEnabled(try c.read(hardening.sysstat_default) orelse "") or
        !std.mem.eql(u8, std.mem.trimEnd(u8, timer.stdout, "\n"), "enabled"))
        try r.add(.fail, id, "sysstat does not collect", .{});
    const acct = try c.run(&.{ "systemctl", "is-active", "acct.service" });
    if (!std.mem.eql(u8, std.mem.trimEnd(u8, acct.stdout, "\n"), "active"))
        try r.add(.fail, id, "process accounting is off", .{});
    if (r.count(.fail) == before) try r.add(.ok, id, "every setting of 07 sec. 4 in effect", .{});
    try secureBoot(c, r);
}

const core_limit = [_][]const u8{
    "runuser", "-u", "nobody", "--", "/usr/bin/prlimit", "--core", "--output=HARD", "--noheadings",
};

/// R-SEC-11, HD-19: the hard core limit a login gets. `nobody`, as `*` in a limits file never
/// applies to root; `runuser -u`, as its PAM session runs `pam_limits` with no systemd user
/// manager; `prlimit`, as `ulimit` would need a shell (ZT-03).
pub fn coreLimit(c: *step.Ctx, r: *Report) !void {
    const id = "R-SEC-11";
    const out = try c.run(&core_limit);
    if (out.ok and std.mem.eql(u8, std.mem.trim(u8, out.stdout, " \n"), "0"))
        return r.add(.ok, id, "the hard core limit of a login is 0", .{});
    try r.add(.fail, id, "the hard core limit of a login is not 0", .{});
}

/// LY-07, HD-18: no Blueman unit is enabled at boot, and on the desktop the mechanism is
/// disabled rather than masked, so the bus activation of the Bluetooth settings still works.
fn blueman(c: *step.Ctx, r: *Report) !void {
    const id = "R-SEC-04";
    const listed = try c.run(&.{
        "systemctl", "list-unit-files", "--state=enabled", "--no-legend",
    });
    var lines = std.mem.splitScalar(u8, listed.stdout, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "blueman")) continue;
        const name = line[0 .. std.mem.indexOfScalar(u8, line, ' ') orelse line.len];
        try r.add(.fail, id, "{s} is enabled at boot (LY-07)", .{name});
    }
    if (c.edition == .server) return;
    for (hardening.disabled) |u| {
        const out = try c.run(&.{ "systemctl", "is-enabled", u });
        const state = std.mem.trimEnd(u8, out.stdout, "\n");
        if (std.mem.eql(u8, state, "enabled")) continue; // reported by the listing above
        if (!std.mem.eql(u8, state, "disabled"))
            try r.add(.fail, id, "{s} is not disabled: {s} (LY-07)", .{ u, state });
    }
}

/// HD-06: each `key = value` line of `body` equals `sysctl -n key`.
fn sysctl(c: *step.Ctx, r: *Report, body: []const u8) !void {
    var lines = std.mem.splitScalar(u8, body, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        const key = std.mem.trim(u8, line[0..eq], " ");
        const want = std.mem.trim(u8, line[eq + 1 ..], " ");
        const out = try c.run(&.{ "sysctl", "-n", key });
        if (!out.ok or !sameWords(out.stdout, want))
            try r.add(.fail, "R-SEC-04", "{s} is not {s}", .{ key, want });
    }
}

/// The fields of `a` and `b` equal, whatever separates them: `sysctl -n` prints the fields of
/// `kernel.printk` tab-separated (E, D10.12), the file writes spaces.
fn sameWords(a: []const u8, b: []const u8) bool {
    var x = std.mem.tokenizeAny(u8, a, " \t\n");
    var y = std.mem.tokenizeAny(u8, b, " \t\n");
    while (true) {
        const p = x.next();
        const q = y.next();
        if (p == null or q == null) return p == null and q == null;
        if (!std.mem.eql(u8, p.?, q.?)) return false;
    }
}

/// Every `install <module> /bin/false` line: modprobe would run /bin/false for it.
fn modules(c: *step.Ctx, r: *Report) !void {
    var lines = std.mem.splitScalar(u8, hardening.files[2].body, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "install ")) continue;
        const module = std.mem.sliceTo(line["install ".len..], ' ');
        const out = try c.run(&.{ "modprobe", "-n", "-v", module });
        if (std.mem.indexOf(u8, out.stdout, "install /bin/false") == null)
            try r.add(.fail, "R-SEC-04", "module {s} can be loaded", .{module});
    }
}

/// HD-07: the options the kernel reports for each mount; `hidepid=2` reads back as
/// `hidepid=invisible` on Linux 5.8 and later.
fn mounts(c: *step.Ctx, r: *Report) !void {
    const want = [_]struct { []const u8, []const []const u8 }{
        .{ "/tmp", &.{ "nosuid", "nodev", "noexec" } },
        .{ "/dev/shm", &.{ "nosuid", "nodev", "noexec" } },
        .{ "/proc", &.{"hidepid=invisible"} },
    };
    for (want) |w| {
        const out = try c.run(&.{ "findmnt", "-n", "-o", "OPTIONS", w[0] });
        var have = std.mem.splitScalar(u8, std.mem.trimEnd(u8, out.stdout, "\n"), ',');
        var found: usize = 0;
        while (have.next()) |o| {
            for (w[1]) |opt| found += @intFromBool(std.mem.eql(u8, o, opt));
        }
        if (found != w[1].len)
            try r.add(.fail, "R-SEC-04", "{s} lacks {s}", .{ w[0], w[1][w[1].len - 1] });
    }
}

/// HD-10: on UEFI, the state mokutil reports.
fn secureBoot(c: *step.Ctx, r: *Report) !void {
    if (c.firmware != .uefi) return;
    const out = try c.run(&.{ "mokutil", "--sb-state" });
    if (std.mem.indexOf(u8, out.stdout, "SecureBoot enabled") == null)
        return r.add(.fail, "R-SEC-04", "Secure Boot is not enabled", .{});
    try r.add(.ok, "R-SEC-04", "SecureBoot enabled", .{});
}

const testing = std.testing;
const fake = @import("../../setup/fake.zig");

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

const aa_json = "{\"version\": \"2\", \"profiles\": {\"/usr/bin/man\": \"enforce\", " ++
    "\"firefox\": \"unconfined\", \"lsb_release\": \"enforce\"}, \"processes\": {}}";

test "R-SEC-02: enabled, enforced, none in complain; the firefox profile on the desktop" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    try t.fake.answer("aa-enabled", "Yes\n");
    try t.fake.answer("aa-status --json", aa_json);
    var r = report(t);
    try apparmor(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqualStrings("2 profiles enforced, none in complain", r.lines.items[0].text);
}

test "R-SEC-02: Debian's complain-mode profiles pass, as apparmor 4.1.0-1 ships them" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("aa-enabled", "Yes\n");
    const json = "{\"profiles\": {\"unix-chkpwd\": \"complain\", " ++
        "\"plasmashell//QtWebEngineProcess\": \"complain\", \"y\": \"enforce\"}}";
    try t.fake.answer("aa-status --json", json);
    var r = report(t);
    try apparmor(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqual(@as(usize, 23), debian_complain.len);
}

test "R-SEC-02: a profile in complain mode fails, as does a missing firefox profile" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    try t.fake.answer("aa-enabled", "Yes\n");
    const json = "{\"profiles\": {\"x\": \"complain\", \"y\": \"enforce\"}}";
    try t.fake.answer("aa-status --json", json);
    var r = report(t);
    try apparmor(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 2), r.count(.fail));
}

/// A server whose settings are in effect.
fn hardened(t: *fake.Root) !void {
    t.ctx.edition = .server;
    t.ctx.firmware = .uefi;
    for (hardening.files) |m| try step.install(&t.ctx, m);
    for (hardening.pam_lines) |l| try t.write(l[0], l[1]);
    var all: std.Io.Writer.Allocating = .init(t.ctx.arena);
    for (hardening.pam_lines) |l| try all.writer.print("{s}\n", .{l[1]});
    try t.write("etc/pam.d/common-auth", all.written());
    for ([_][]const u8{ hardening.kernel.body, hardening.net.body }) |body| {
        var lines = std.mem.splitScalar(u8, body, '\n');
        while (lines.next()) |line| {
            if (line.len == 0 or line[0] == '#') continue;
            const eq = std.mem.indexOfScalar(u8, line, '=').?;
            const key = std.mem.trim(u8, line[0..eq], " ");
            const value = std.mem.trim(u8, line[eq + 1 ..], " ");
            const cmd = try std.fmt.allocPrint(t.ctx.arena, "sysctl -n {s}", .{key});
            try t.fake.answer(cmd, try std.fmt.allocPrint(t.ctx.arena, "{s}\n", .{value}));
        }
    }
    try t.fake.answer("modprobe -n -v ", "install /bin/false\n");
    try t.fake.answer("findmnt -n -o OPTIONS /tmp", "rw,nosuid,nodev,noexec,relatime\n");
    try t.fake.answer("findmnt -n -o OPTIONS /dev/shm", "rw,nosuid,nodev,noexec\n");
    const proc = "rw,nosuid,nodev,noexec,relatime,gid=996,hidepid=invisible\n";
    try t.fake.answer("findmnt -n -o OPTIONS /proc", proc);
    try t.fake.answer("systemctl is-enabled ", "masked\n");
    try t.fake.answer("mokutil --sb-state", "SecureBoot enabled\n");
    try t.write(hardening.sysstat_default, "ENABLED=\"true\"\n");
    try t.fake.answer("systemctl is-active acct.service", "active\n");
    try t.fake.answer("systemctl is-enabled sysstat-collect.timer", "enabled\n");
    try t.fake.answer("systemctl list-unit-files --state=enabled", "ssh.service enabled enabled\n");
}

test "R-SEC-04: a sysctl of several fields is read back tab-separated (HD-17)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try hardened(t);
    try t.fake.answer("sysctl -n kernel.printk", "3\t4\t1\t3\n");
    var r = report(t);
    try settings(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try t.fake.answer("sysctl -n kernel.printk", "7\t4\t1\t7\n");
    var f = report(t);
    try settings(&t.ctx, &f);
    try testing.expect(f.has(.fail, "kernel.printk is not 3 4 1 3"));
}

test "R-SEC-04: every setting read back; Secure Boot on UEFI" {
    var t = try fake.Root.init();
    defer t.deinit();
    try hardened(t);
    var r = report(t);
    try settings(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqual(@as(usize, 2), r.count(.ok));
}

test "R-SEC-04: a sysctl value, a module, a mount option, a mask, accounting each fail" {
    var t = try fake.Root.init();
    defer t.deinit();
    try hardened(t);
    try t.fake.answer("sysctl -n kernel.kptr_restrict", "1\n");
    try t.fake.answer("modprobe -n -v dccp", "insmod /lib/modules/dccp.ko\n");
    try t.fake.answer("findmnt -n -o OPTIONS /tmp", "rw,nosuid,nodev\n");
    try t.fake.answer("systemctl is-enabled cups.service", "disabled\n");
    try t.fake.answer("mokutil --sb-state", "SecureBoot disabled\n");
    try t.write(hardening.sysstat_default, "ENABLED=\"false\"\n");
    try t.fake.answer("systemctl is-active acct.service", "inactive\n");
    var r = report(t);
    try settings(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 7), r.count(.fail));
}

test "R-SEC-04: no Blueman unit enabled at boot; the mechanism disabled, not masked (LY-07)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try hardened(t);
    t.ctx.edition = .desktop;
    try t.fake.answer("systemctl is-enabled blueman-mechanism.service", "disabled\n");
    var r = report(t);
    try settings(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    const listed = "bluetooth.service enabled enabled\nblueman-mechanism.service enabled enabled\n";
    try t.fake.answer("systemctl list-unit-files --state=enabled", listed);
    try t.fake.answer("systemctl is-enabled blueman-mechanism.service", "enabled\n");
    var f = report(t);
    try settings(&t.ctx, &f);
    try testing.expect(f.has(.fail, "blueman-mechanism.service is enabled at boot (LY-07)"));
    // Masked would refuse the bus activation the person's Bluetooth settings rely on.
    try t.fake.answer("systemctl list-unit-files --state=enabled", "ssh.service enabled enabled\n");
    try t.fake.answer("systemctl is-enabled blueman-mechanism.service", "masked\n");
    var m = report(t);
    try settings(&t.ctx, &m);
    try testing.expect(m.has(.fail, "blueman-mechanism.service is not disabled: masked (LY-07)"));
}

test "R-SEC-04: sysstat's timer disabled, as the guide relaxes it, fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try hardened(t);
    try t.fake.answer("systemctl is-enabled sysstat-collect.timer", "disabled\n");
    var r = report(t);
    try settings(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.fail));
}

test "R-SEC-11: the hard core limit of a login, zero passes, anything else fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    const cmd = "runuser -u nobody -- /usr/bin/prlimit --core --output=HARD --noheadings";
    try t.fake.answer(cmd, "0\n");
    var r = report(t);
    try coreLimit(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.ok));
    try t.fake.answer(cmd, "unlimited\n");
    var f = report(t);
    try coreLimit(&t.ctx, &f);
    try testing.expect(f.has(.fail, "the hard core limit of a login is not 0"));
    try t.fake.refuse(cmd, "runuser: failed");
    var e = report(t);
    try coreLimit(&t.ctx, &e);
    try testing.expectEqual(@as(usize, 1), e.count(.fail));
}
