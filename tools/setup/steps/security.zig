// SPDX-License-Identifier: BSD-2-Clause
//! Step 6 `security` of 03-installer sec. 3, firewall and updates part (07-security sec. 2
//! and 3, R-SEC-01, R-SEC-03; ST-10): the nftables ruleset in `/etc/nftables.conf` with the
//! local chain fed by `/etc/zethro/local/nftables*.conf` (FW-01) and `nftables.service`
//! enabled and loaded; unattended-upgrades limited to Debian's security origin, daily, with
//! unused dependencies removed and no reboot; needrestart in list mode. AppArmor, sysctl,
//! mounts and sudo arrive with D05.1.
//!
//! Invariants: the ruleset is loaded only after `nft -c` accepted the new file (ST-02); a
//! rejected file leaves the running ruleset and the old file.

const std = @import("std");
const step = @import("../step.zig");

pub const step_def: step.Step = .{ .name = "security", .check = check, .apply = apply };

pub const nftables: step.Managed = .{
    .path = "etc/nftables.conf",
    .rule = "FW-01",
    .body = step.body(@embedFile("conf_nftables")),
    .validate = nftCheck,
};
pub const unattended: step.Managed = .{
    .path = "etc/apt/apt.conf.d/52-zethro-unattended-upgrades",
    .rule = "R-SEC-03",
    .body = step.body(@embedFile("conf_unattended")),
    .validate = aptConfig,
};
pub const needrestart: step.Managed = .{
    .path = "etc/needrestart/conf.d/50-zethro.conf",
    .rule = "R-SEC-03",
    .body = step.body(@embedFile("conf_needrestart")),
    .validate = perlCheck,
};

const files = [_]step.Managed{ nftables, unattended, needrestart };

fn nftCheck(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "nft", "-c", "-f", candidate });
}

fn aptConfig(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "apt-config", "-c", candidate, "dump" });
}

fn perlCheck(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "perl", "-c", candidate });
}

pub fn check(c: *step.Ctx) !bool {
    for (files) |m| if (!try step.current(c, m)) return false;
    const enabled = try c.run(&.{ "systemctl", "is-enabled", "nftables.service" });
    const active = try c.run(&.{ "systemctl", "is-active", "nftables.service" });
    return std.mem.eql(u8, std.mem.trimEnd(u8, enabled.stdout, "\n"), "enabled") and
        std.mem.eql(u8, std.mem.trimEnd(u8, active.stdout, "\n"), "active");
}

pub fn apply(c: *step.Ctx) !void {
    for (files) |m| if (!try step.current(c, m)) try step.install(c, m);
    _ = try c.must(&.{ "systemctl", "enable", "nftables.service" });
    _ = try c.must(&.{ "systemctl", "reload-or-restart", "nftables.service" });
}

const testing = std.testing;
const fake = @import("../fake.zig");

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

test "ruleset: one table, policies, SSH, ICMP limits, local chain before the logged drop" {
    const r = nftables.body;
    for ([_][]const u8{
        "flush ruleset",
        "table inet zethro",
        "chain input",
        "policy drop;",
        "ct state established,related accept",
        "iif \"lo\" accept",
        "tcp dport 22 accept",
        "limit rate 10/second",
        "jump local",
        "include \"/etc/zethro/local/nftables*.conf\"",
        "limit rate 5/minute log prefix \"zethro-drop \"",
        "chain forward",
        "chain output",
        "policy accept;",
    }) |want| if (!has(r, want)) {
        std.debug.print("missing: {s}\n", .{want});
        return error.Missing;
    };
    try testing.expect(std.mem.indexOf(u8, r, "jump local").? <
        std.mem.indexOf(u8, r, "log prefix").?);
    try testing.expectEqual(@as(std.posix.mode_t, 0o644), nftables.mode);
}

test "unattended-upgrades: the security origin alone, daily, unused dependencies, no reboot" {
    const u = unattended.body;
    try testing.expect(has(u, "#clear Unattended-Upgrade::Origins-Pattern;"));
    const origin = "origin=Debian,codename=${distro_codename}-security,label=Debian-Security";
    try testing.expect(has(u, origin));
    try testing.expect(has(u, "Unattended-Upgrade::Remove-Unused-Dependencies \"true\";"));
    try testing.expect(has(u, "Unattended-Upgrade::Automatic-Reboot \"false\";"));
    try testing.expect(has(u, "APT::Periodic::Update-Package-Lists \"1\";"));
    try testing.expect(has(u, "APT::Periodic::Unattended-Upgrade \"1\";"));
    try testing.expect(has(needrestart.body, "$nrconf{restart} = 'l';"));
}

test "apply: each file checked by its consumer, then nftables enabled and loaded; check holds" {
    var t = try fake.Root.init();
    defer t.deinit();
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(t.fake.called("nft -c -f "));
    try testing.expect(t.fake.called("apt-config -c "));
    try testing.expect(t.fake.called("perl -c "));
    try testing.expect(t.fake.called("systemctl enable nftables.service"));
    try testing.expect(t.fake.called("systemctl reload-or-restart nftables.service"));
    try t.fake.answer("systemctl is-enabled nftables.service", "enabled\n");
    try t.fake.answer("systemctl is-active nftables.service", "active\n");
    try testing.expect(try check(&t.ctx));
}

test "a ruleset nft rejects leaves the old file and the loaded rules" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write("etc/nftables.conf", "old\n");
    try t.fake.refuse("nft -c", "Error: syntax error");
    try testing.expectError(error.Invalid, apply(&t.ctx));
    try testing.expectEqualStrings("old\n", (try t.ctx.read("etc/nftables.conf")).?);
    try testing.expect(!t.fake.called("systemctl reload-or-restart"));
}
