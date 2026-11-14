// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Step 5 `network` of 03-installer sec. 3, network part (06-network sec. 1 to 3, R-NET-01,
//! R-NET-03, R-NET-05): the netplan file with the edition's renderer, Debian's interfaces
//! file migrated into it (NP-01), systemd-resolved with its drop-in and the stub link, and
//! systemd-timesyncd. The netplan file is checked by `netplan generate` on a copy of the
//! tree before it takes effect, so a wrong file leaves the running one (NP-03, ST-02). A
//! Wi-Fi interface goes to its own file, mode 0600, for `wpa_supplicant` (NP-06).
//!
//! Invariants: the interfaces file is replaced only after the netplan file that takes its
//! place is in place, and its original is kept as `interfaces.zethro-backup` (NP-01); a
//! Wi-Fi passphrase is written to the Wi-Fi file alone and never logged (ST-06).

const std = @import("std");
const step = @import("../step.zig");
const interfaces = @import("../interfaces.zig");

pub const netplan_path = "etc/netplan/zethro.yaml";
pub const wifi_path = "etc/netplan/zethro-wifi.yaml";
/// NP-06: netplan's networkd renderer needs it for a Wi-Fi interface.
pub const wpa_supplicant = "usr/sbin/wpa_supplicant";
pub const resolved_path = "etc/systemd/resolved.conf.d/50-zethro-dns.conf";
pub const interfaces_path = "etc/network/interfaces";
pub const backup_path = "etc/network/interfaces.zethro-backup";
pub const stub_link = "etc/resolv.conf";
pub const stub_target = "../run/systemd/resolve/stub-resolv.conf";

const netplan_body = step.body(@embedFile("conf_netplan"));
const resolved_body = step.body(@embedFile("conf_resolved"));

pub const step_def: step.Step = .{ .name = "network", .check = check, .apply = apply };

/// The netplan file of the edition (06 sec. 2): the repository's file with the renderer of
/// 06 sec. 1, then what NP-01 and NP-05 migrated.
pub fn netplan(c: *step.Ctx, migrated: interfaces.Migrated) !step.Managed {
    var out: std.Io.Writer.Allocating = .init(c.arena);
    const server_renderer = "  renderer: networkd\n";
    const at = comptime std.mem.indexOf(u8, netplan_body, server_renderer).?;
    try out.writer.writeAll(netplan_body[0..at]);
    const desktop_renderer = "  renderer: NetworkManager\n";
    try out.writer.writeAll(if (c.edition == .server) server_renderer else desktop_renderer);
    try out.writer.writeAll(netplan_body[at + server_renderer.len ..]);
    try interfaces.write(&out.writer, migrated);
    return .{
        .path = netplan_path,
        .rule = "R-NET-01",
        .body = out.written(),
        .mode = 0o600,
        .validate = netplanGenerate,
    };
}

/// NP-06: the Wi-Fi interfaces' own netplan file, mode 0600.
pub fn wifiFile(c: *step.Ctx, wifis: []const interfaces.Wifi) !step.Managed {
    var out: std.Io.Writer.Allocating = .init(c.arena);
    try out.writer.writeAll("network:\n  version: 2\n");
    try interfaces.writeWifis(&out.writer, wifis);
    return .{
        .path = wifi_path,
        .rule = "R-NET-01",
        .body = out.written(),
        .mode = 0o600,
        .validate = netplanGenerate,
    };
}

const check_root = "run/zethro-setup/netplan";

/// NP-03: `netplan generate` over a copy of `/etc/netplan` with the candidate in place of
/// the file it replaces, so the whole configuration is checked as it will be.
fn netplanGenerate(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    const name = std.fs.path.basename(candidate);
    const suffix = ".zethro-new";
    if (name[0] != '.' or !std.mem.endsWith(u8, name, suffix)) return error.NotACandidate;
    const target = name[1 .. name.len - suffix.len];
    const dir = check_root ++ "/etc/netplan";
    try c.root.deleteTree(c.io, check_root);
    try c.root.createDirPath(c.io, dir);
    var src = try c.root.openDir(c.io, "etc/netplan", .{ .iterate = true });
    defer src.close(c.io);
    var it = src.iterate();
    while (try it.next(c.io)) |e| {
        if (e.kind != .file or e.name[0] == '.' or !std.mem.endsWith(u8, e.name, ".yaml")) continue;
        const to = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ dir, e.name });
        try std.Io.Dir.copyFile(src, e.name, c.root, to, c.io, .{});
    }
    const to = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ dir, target });
    try std.Io.Dir.copyFile(std.Io.Dir.cwd(), candidate, c.root, to, c.io, .{});
    const argv = [_][]const u8{ "netplan", "generate", "--root-dir", try c.abs(check_root) };
    return c.arena.dupe([]const u8, &argv);
}

const local_netplan: step.Local = .{
    .name = "zethro.yaml",
    .dir = "etc/netplan",
    .validate = netplanGenerate,
};
const local_resolved: step.Local = .{
    .name = "50-zethro-dns.conf",
    .dir = "etc/systemd/resolved.conf.d",
};

pub const resolved: step.Managed = .{
    .path = resolved_path,
    .rule = "R-NET-05",
    .body = resolved_body,
};

/// The units of 06 sec. 1 and 3 for the edition.
pub fn units(edition: step.Edition) []const []const u8 {
    const common = .{ "systemd-resolved.service", "systemd-timesyncd.service" };
    return switch (edition) {
        .server => &(.{"systemd-networkd.service"} ++ common),
        .desktop => &(.{"NetworkManager.service"} ++ common),
    };
}

/// What to carry into the netplan file: from the interfaces file before the migration, from
/// its backup after.
fn carried(c: *step.Ctx, live: ?interfaces.Config) !interfaces.Migrated {
    if (live) |cfg| if (!cfg.empty()) return cfg.migrated;
    const backup = try c.read(backup_path) orelse return .{};
    return (try interfaces.parse(c.arena, backup)).migrated;
}

fn stubLinked(c: *step.Ctx) !bool {
    var buf: [256]u8 = undefined;
    const n = c.root.readLink(c.io, stub_link, &buf) catch |err| switch (err) {
        error.FileNotFound, error.NotLink => return false,
        else => return err,
    };
    return std.mem.eql(u8, buf[0..n], stub_target);
}

/// NP-06: the backup holds the Wi-Fi passphrase, so no one but root reads it.
fn backupPrivate(c: *step.Ctx) !bool {
    const st = c.root.statFile(c.io, backup_path, .{}) catch |err| switch (err) {
        error.FileNotFound => return true,
        else => return err,
    };
    return st.permissions.toMode() & 0o077 == 0;
}

pub fn check(c: *step.Ctx) !bool {
    if (!try backupPrivate(c)) return false;
    const text = try c.read(interfaces_path);
    const live = if (text) |x| interfaces.parse(c.arena, x) catch return false else null;
    if (live) |cfg| if (!cfg.empty()) return false;
    const m = try carried(c, live);
    if (!try step.current(c, try netplan(c, m))) return false;
    if (m.wifis.len > 0 and !try step.current(c, try wifiFile(c, m.wifis))) return false;
    if (!try step.current(c, resolved)) return false;
    if (!try step.localCurrent(c, local_netplan)) return false;
    if (!try step.localCurrent(c, local_resolved)) return false;
    if (!try stubLinked(c)) return false;
    for (units(c.edition)) |u| {
        const out = try c.run(&.{ "systemctl", "is-enabled", u });
        if (!std.mem.eql(u8, std.mem.trimEnd(u8, out.stdout, "\n"), "enabled")) return false;
    }
    return true;
}

pub fn apply(c: *step.Ctx) !void {
    const text = try c.read(interfaces_path);
    const live = if (text) |x| try interfaces.parse(c.arena, x) else null;
    const migrate = if (live) |cfg| !cfg.empty() else false;
    if (migrate) try noIncludedFiles(c);
    const m = try carried(c, live);
    if (m.wifis.len > 0) try haveWpaSupplicant(c);
    try step.install(c, try netplan(c, m));
    if (m.wifis.len > 0) try step.install(c, try wifiFile(c, m.wifis));
    try step.localInstall(c, local_netplan);
    try step.install(c, resolved);
    try step.localInstall(c, local_resolved);
    if (migrate) {
        for (live.?.names) |n| _ = try c.must(&.{ "ifdown", "--force", n });
        try step.writeAtomic(c, backup_path, text.?, 0o600, null);
        try step.writeAtomic(c, interfaces_path, interfaces.loopback, 0o644, null);
    }
    if (!try backupPrivate(c))
        try c.root.setFilePermissions(c.io, backup_path, .fromMode(0o600), .{});
    if (!try stubLinked(c)) {
        const tmp = "etc/.resolv.conf.zethro-new";
        try c.root.createDirPath(c.io, "etc");
        c.root.deleteFile(c.io, tmp) catch |err| if (err != error.FileNotFound) return err;
        try c.root.symLink(c.io, stub_target, tmp, .{});
        try std.Io.Dir.rename(c.root, tmp, c.root, stub_link, c.io);
    }
    for (units(c.edition)) |u| _ = try c.must(&.{ "systemctl", "enable", "--now", u });
    // A resolved that already ran, as on a stock system, reads the drop-in on restart.
    _ = try c.must(&.{ "systemctl", "try-restart", "systemd-resolved.service" });
    _ = try c.must(&.{ "netplan", "apply" });
}

/// NP-06: without `wpa_supplicant` a migrated Wi-Fi interface would have no network.
fn haveWpaSupplicant(c: *step.Ctx) !void {
    _ = c.root.statFile(c.io, wpa_supplicant, .{}) catch |err| switch (err) {
        error.FileNotFound => return error.Unmigratable,
        else => return err,
    };
}

/// NP-01 covers the interfaces file alone; files its `source` line pulls in stop the step.
fn noIncludedFiles(c: *step.Ctx) !void {
    var dir = c.root.openDir(c.io, "etc/network/interfaces.d", .{ .iterate = true }) catch |err|
        switch (err) {
            error.FileNotFound => return,
            else => return err,
        };
    defer dir.close(c.io);
    var it = dir.iterate();
    if (try it.next(c.io) != null) return error.Unmigratable;
}

const testing = std.testing;
const fake = @import("../fake.zig");

const installer_file =
    \\source /etc/network/interfaces.d/*
    \\auto lo
    \\iface lo inet loopback
    \\allow-hotplug enp0s2
    \\iface enp0s2 inet dhcp
    \\
;

fn enabled(t: *fake.Root) !void {
    try t.fake.on("systemctl is-enabled", .{ .ok = true, .stdout = "enabled\n", .stderr = "" });
}

test "netplan: renderer by edition, every Ethernet interface by DHCP, mode 0600" {
    var t = try fake.Root.init();
    defer t.deinit();
    const s = try netplan(&t.ctx, .{});
    try testing.expectEqual(@as(std.posix.mode_t, 0o600), s.mode);
    try testing.expect(std.mem.indexOf(u8, s.body, "  renderer: networkd\n") != null);
    try testing.expect(std.mem.indexOf(u8, s.body, "dhcp4: true") != null);
    try testing.expect(std.mem.indexOf(u8, s.body, "dhcp6: true") != null);
    t.ctx.edition = .desktop;
    const d = try netplan(&t.ctx, .{});
    try testing.expect(std.mem.indexOf(u8, d.body, "  renderer: NetworkManager\n") != null);
    try testing.expect(std.mem.indexOf(u8, d.body, "networkd") == null);
}

test "resolved drop-in parses: [Resolve], DNS over TLS, DNSSEC, no LLMNR (CF-02)" {
    var section: []const u8 = "";
    var dot = false;
    var dnssec = false;
    // 06 sec. 3: LLMNR off; resolved's default is on.
    var llmnr = true;
    var it = std.mem.splitScalar(u8, resolved_body, '\n');
    while (it.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        if (line[0] == '[') {
            section = line;
            continue;
        }
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse return error.NotKeyValue;
        try testing.expectEqualStrings("[Resolve]", section);
        const key = line[0..eq];
        const value = line[eq + 1 ..];
        if (std.mem.eql(u8, key, "DNSOverTLS")) dot = std.mem.eql(u8, value, "opportunistic");
        if (std.mem.eql(u8, key, "DNSSEC")) dnssec = std.mem.eql(u8, value, "allow-downgrade");
        if (std.mem.eql(u8, key, "LLMNR")) llmnr = !std.mem.eql(u8, value, "no");
    }
    try testing.expect(dot and dnssec and !llmnr);
}

test "apply on a stage-1 system: netplan in place, interfaces migrated, units on" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(interfaces_path, installer_file);
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(t.fake.called("netplan generate --root-dir "));
    try testing.expect(t.fake.called("ifdown --force enp0s2"));
    try testing.expect(t.fake.called("systemctl enable --now systemd-networkd.service"));
    try testing.expect(t.fake.called("systemctl enable --now systemd-resolved.service"));
    try testing.expect(t.fake.called("systemctl enable --now systemd-timesyncd.service"));
    try testing.expect(t.fake.called("netplan apply"));
    // A resolved already running reads the drop-in only when restarted.
    try testing.expect(t.fake.called("systemctl try-restart systemd-resolved.service"));
    try testing.expectEqualStrings(installer_file, (try t.ctx.read(backup_path)).?);
    try testing.expectEqualStrings(interfaces.loopback, (try t.ctx.read(interfaces_path)).?);
    var buf: [256]u8 = undefined;
    const n = try t.ctx.root.readLink(t.ctx.io, stub_link, &buf);
    try testing.expectEqualStrings(stub_target, buf[0..n]);
    try enabled(t);
    try testing.expect(try check(&t.ctx));
}

test "a static interface is carried into the netplan file" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(interfaces_path, "auto eth0\niface eth0 inet static\n address 192.0.2.10/24\n");
    try apply(&t.ctx);
    const got = (try t.ctx.read(netplan_path)).?;
    try testing.expect(std.mem.indexOf(u8, got, "addresses: [192.0.2.10/24]") != null);
}

test "a netplan file netplan rejects leaves the old one and the interfaces file" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(interfaces_path, installer_file);
    try t.write(netplan_path, "old\n");
    const err = "zethro.yaml:4:3: Error";
    try t.fake.on("netplan generate", .{ .ok = false, .stdout = "", .stderr = err });
    try testing.expectError(error.Invalid, apply(&t.ctx));
    try testing.expectEqualStrings("old\n", (try t.ctx.read(netplan_path)).?);
    try testing.expectEqualStrings(installer_file, (try t.ctx.read(interfaces_path)).?);
    try testing.expect(!t.fake.called("netplan apply"));
}

test "an interfaces file the migration does not cover stops the step untouched" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write(interfaces_path, "iface br0 inet dhcp\n bridge_ports eth0\n");
    try testing.expectError(error.Unmigratable, apply(&t.ctx));
    try testing.expect(try t.ctx.read(netplan_path) == null);
}

test {
    _ = @import("network_wifi_test.zig");
}
