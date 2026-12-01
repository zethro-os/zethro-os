// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The step `options` of 03-installer sec. 3, after `security` (ST-16; R-SEC-10; 07-security
//! HD-04, HD-15, HD-16): the security options `/etc/zethro/options` names. USBGuard's service
//! enabled, Debian's package having written its policy from the devices present, and skipped
//! by a drop-in on a machine without a USB bus; auditd with
//! the baseline rules beside Debian's; on the server the strict profile, its rules included by
//! the managed ruleset and SSH masked. An option no longer named loses the step's files, and
//! SSH comes back with the strict profile's end; the `apt` step purges its package (PK-04).
//!
//! Invariants: the options file is parsed by allow-list before anything runs (SC-02); the
//! strict rules are loaded only after `nft -c` accepted them (ST-02); commands by argument
//! vector (SC-05).

const std = @import("std");
const step = @import("../step.zig");
const choices = @import("../choices.zig");

pub const step_def: step.Step = .{ .name = "options", .check = check, .apply = apply };

/// ST-16: the unit skipped on a machine without a USB bus, where the daemon cannot start.
pub const usbguard_dropin: step.Managed = .{
    .path = "etc/systemd/system/usbguard.service.d/zethro.conf",
    .rule = "ST-16",
    .body = step.body(@embedFile("conf_usbguard_dropin")),
};

/// HD-15: the baseline rules, loaded by `augenrules` with Debian's `audit.rules`. No
/// validator reads a lone rules file without loading it; a unit test parses it (CF-02).
pub const audit_rules: step.Managed = .{
    .path = "etc/audit/rules.d/50-zethro.rules",
    .rule = "HD-15",
    .body = step.body(@embedFile("conf_audit_rules")),
};

/// HD-16: the strict profile's rules, which the managed ruleset includes.
pub const strict_rules: step.Managed = .{
    .path = "etc/nftables.d/zethro-strict.nft",
    .rule = "HD-16",
    .body = step.body(@embedFile("conf_nftables_strict")),
    .validate = nftCheck,
    .local = "nftables.conf",
};

/// HD-15: the key of each group of baseline rules, as `auditctl -l` lists them.
pub const audit_keys = [_][]const u8{
    "zethro-identity", "zethro-sudo", "zethro-ssh",   "zethro-firewall", "zethro-config",
    "zethro-modules",  "zethro-time", "zethro-mount", "zethro-root",
};

const ssh_units = [_][]const u8{ "ssh.service", "ssh.socket" };

fn nftCheck(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "nft", "-c", "-f", candidate });
}

fn state(c: *step.Ctx, verb: []const u8, unit: []const u8) ![]const u8 {
    const out = try c.run(&.{ "systemctl", verb, unit });
    return std.mem.trimEnd(u8, out.stdout, "\n");
}

/// True when `unit` is enabled and active.
pub fn running(c: *step.Ctx, unit: []const u8) !bool {
    return std.mem.eql(u8, try state(c, "is-enabled", unit), "enabled") and
        std.mem.eql(u8, try state(c, "is-active", unit), "active");
}

/// True when every key of HD-15 is in the rules auditd has loaded: `auditctl -l` lists a
/// watch with `-k <key>` and a syscall rule with `-F key=<key>`.
pub fn keysLoaded(c: *step.Ctx) !bool {
    const out = try c.run(&.{ "auditctl", "-l" });
    if (!out.ok) return false;
    for (audit_keys) |k| {
        const watch = try std.fmt.allocPrint(c.arena, "-k {s}\n", .{k});
        const rule = try std.fmt.allocPrint(c.arena, "-F key={s}\n", .{k});
        if (std.mem.indexOf(u8, out.stdout, watch) == null and
            std.mem.indexOf(u8, out.stdout, rule) == null) return false;
    }
    return true;
}

/// True when the machine has a USB bus for USBGuard to guard.
pub fn usbBus(c: *step.Ctx) bool {
    var dir = c.root.openDir(c.io, "sys/bus/usb/devices", .{}) catch return false;
    dir.close(c.io);
    return true;
}

/// ST-16: the drop-in current, the service enabled, and active where there is a USB bus.
pub fn usbguardSettled(c: *step.Ctx) !bool {
    if (!try step.current(c, usbguard_dropin)) return false;
    if (usbBus(c)) return running(c, "usbguard.service");
    return std.mem.eql(u8, try state(c, "is-enabled", "usbguard.service"), "enabled");
}

/// True when both SSH units are masked.
pub fn sshMasked(c: *step.Ctx) !bool {
    for (ssh_units) |u| if (!std.mem.eql(u8, try state(c, "is-enabled", u), "masked"))
        return false;
    return true;
}

pub fn check(c: *step.Ctx) !bool {
    const set = try choices.read(c);
    if (set.contains(.usbguard) and !try usbguardSettled(c)) return false;
    if (set.contains(.auditd)) {
        if (!try step.current(c, audit_rules)) return false;
        if (!try running(c, "auditd.service") or !try keysLoaded(c)) return false;
    } else if (try c.read(audit_rules.path) != null) return false;
    if (set.contains(.strict))
        return try step.current(c, strict_rules) and try sshMasked(c);
    return try c.read(strict_rules.path) == null;
}

pub fn apply(c: *step.Ctx) !void {
    const set = try choices.read(c);
    if (set.contains(.usbguard) and !try usbguardSettled(c)) try usbguard(c);
    if (set.contains(.auditd)) try auditd(c) else try remove(c, audit_rules.path);
    if (set.contains(.strict)) try strict(c) else try lenient(c);
}

fn usbguard(c: *step.Ctx) !void {
    if (!try step.current(c, usbguard_dropin)) {
        try step.install(c, usbguard_dropin);
        _ = try c.must(&.{ "systemctl", "daemon-reload" });
    }
    if (!usbBus(c)) {
        _ = try c.must(&.{ "systemctl", "enable", "usbguard.service" });
    } else if (!try running(c, "usbguard.service"))
        _ = try c.must(&.{ "systemctl", "enable", "--now", "usbguard.service" });
}

fn auditd(c: *step.Ctx) !void {
    if (!try step.current(c, audit_rules)) try step.install(c, audit_rules);
    _ = try c.must(&.{ "systemctl", "enable", "--now", "auditd.service" });
    _ = try c.must(&.{ "augenrules", "--load" });
    if (!try keysLoaded(c)) return error.AuditRulesNotLoaded;
}

fn strict(c: *step.Ctx) !void {
    if (!try step.current(c, strict_rules)) {
        try step.install(c, strict_rules);
        _ = try c.must(&.{ "systemctl", "reload-or-restart", "nftables.service" });
    }
    if (try sshMasked(c)) return;
    _ = try c.must(&.{ "systemctl", "disable", "--now", ssh_units[0], ssh_units[1] });
    _ = try c.must(&.{ "systemctl", "mask", ssh_units[0], ssh_units[1] });
}

/// The strict profile's end, known by its file: SSH back as 06-network has it, then the
/// rules out of the ruleset. Without the file, masked SSH is the administrator's own.
fn lenient(c: *step.Ctx) !void {
    if (try c.read(strict_rules.path) == null) return;
    if (try sshMasked(c)) {
        _ = try c.must(&.{ "systemctl", "unmask", ssh_units[0], ssh_units[1] });
        _ = try c.must(&.{ "systemctl", "enable", "--now", "ssh.service" });
    }
    try remove(c, strict_rules.path);
    _ = try c.must(&.{ "systemctl", "reload-or-restart", "nftables.service" });
}

fn remove(c: *step.Ctx, path: []const u8) !void {
    c.root.deleteFile(c.io, path) catch |err| if (err != error.FileNotFound) return err;
}

test {
    _ = @import("options_test.zig");
}
