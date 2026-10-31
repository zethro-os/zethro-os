// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Step 6 `security` of 03-installer sec. 3, firewall and updates part (07-security sec. 2
//! and 3, R-SEC-01, R-SEC-03; ST-10): the nftables ruleset in `/etc/nftables.d/zethro.nft`
//! with the local chain fed by `/etc/zethro/local/nftables*.conf` (FW-01), loaded by
//! `nftables.service` through a drop-in, so Debian's `/etc/nftables.conf` stays as shipped
//! (STANDARD CF-04), and the service enabled and loaded; unattended-upgrades limited to
//! Debian's security origin, daily, with unused dependencies removed and no reboot;
//! needrestart in list mode; and the hardening settings of sec. 4 (`hardening.zig`, D05.1).
//!
//! Invariants: the ruleset is loaded only after `nft -c` accepted the new file (ST-02); a
//! rejected file leaves the running ruleset and the old file.

const std = @import("std");
const step = @import("../step.zig");
const hardening = @import("hardening.zig");

pub const step_def: step.Step = .{ .name = "security", .check = check, .apply = apply };

pub const nftables: step.Managed = .{
    .path = "etc/nftables.d/zethro.nft",
    .rule = "FW-01",
    .body = step.body(@embedFile("conf_nftables")),
    .validate = nftCheck,
    .local = "nftables.conf",
};
/// 07 sec. 2: `nftables.service` loads the managed ruleset instead of Debian's file. No
/// validator for a drop-in; a unit test parses it (CF-02).
pub const unit_dropin: step.Managed = .{
    .path = "etc/systemd/system/nftables.service.d/zethro.conf",
    .rule = "FW-01",
    .body = step.body(@embedFile("conf_nftables_dropin")),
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

const files = [_]step.Managed{ nftables, unit_dropin, unattended, needrestart };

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
    if (!try hardening.check(c)) return false;
    const enabled = try c.run(&.{ "systemctl", "is-enabled", "nftables.service" });
    const active = try c.run(&.{ "systemctl", "is-active", "nftables.service" });
    return std.mem.eql(u8, std.mem.trimEnd(u8, enabled.stdout, "\n"), "enabled") and
        std.mem.eql(u8, std.mem.trimEnd(u8, active.stdout, "\n"), "active");
}

pub fn apply(c: *step.Ctx) !void {
    for (files) |m| if (!try step.current(c, m)) try step.install(c, m);
    // The drop-in takes effect for systemd only after a reload of its configuration.
    _ = try c.must(&.{ "systemctl", "daemon-reload" });
    _ = try c.must(&.{ "systemctl", "enable", "nftables.service" });
    _ = try c.must(&.{ "systemctl", "reload-or-restart", "nftables.service" });
    if (!try hardening.check(c)) try hardening.apply(c);
}

const testing = std.testing;
const fake = @import("../fake.zig");

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

test "ruleset: one table, policies, SSH's chain, ICMP limits, local chain, the logged drop" {
    const r = nftables.body;
    for ([_][]const u8{
        "flush ruleset",
        "table inet zethro",
        "chain input",
        "policy drop;",
        "ct state established,related accept",
        "iif \"lo\" accept",
        "icmpv6 type packet-too-big limit rate 10/second accept",
        "ip6 saddr fe80::/10 udp sport 547 udp dport 546 accept",
        // 07 sec. 2: SSH in its own chain, which the strict profile empties (HD-16).
        "jump ssh",
        "chain ssh {\n\t\ttcp dport 22 accept\n\t}",
        "include \"/etc/nftables.d/zethro-strict*.nft\"",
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
    try testing.expect(std.mem.indexOf(u8, r, "jump ssh").? <
        std.mem.indexOf(u8, r, "jump local").?);
    // The strict file after the table it changes, before the administrator's lines.
    try testing.expect(std.mem.indexOf(u8, r, "zethro-strict*.nft").? <
        std.mem.indexOf(u8, r, "/etc/zethro/local/nftables*.conf\"").?);
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, r, "dport 22"));
    try testing.expectEqual(@as(std.posix.mode_t, 0o644), nftables.mode);
    try testing.expectEqualStrings("etc/nftables.d/zethro.nft", nftables.path);
    // FW-01: the header points at the local file the ruleset includes.
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const full = try step.text(a.allocator(), nftables);
    try testing.expect(has(full, "edit /etc/zethro/local/nftables.conf instead"));
}

test "drop-in: Debian's ExecStart and ExecReload cleared, both load the Zethro ruleset" {
    // CF-02: no validator for a unit drop-in; this test parses it.
    const d = unit_dropin.body;
    const where = "etc/systemd/system/nftables.service.d/zethro.conf";
    try testing.expectEqualStrings(where, unit_dropin.path);
    var section: []const u8 = "";
    var cleared = [_]bool{ false, false };
    var set = [_]bool{ false, false };
    var lines = std.mem.splitScalar(u8, d, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        if (line[0] == '[') {
            section = line;
            continue;
        }
        try testing.expectEqualStrings("[Service]", section);
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse return error.NoAssignment;
        const key, const value = .{ line[0..eq], line[eq + 1 ..] };
        const i: usize = if (std.mem.eql(u8, key, "ExecStart")) 0 else if (std.mem.eql(
            u8,
            key,
            "ExecReload",
        )) 1 else return error.UnknownKey;
        if (value.len == 0) {
            try testing.expect(!set[i]);
            cleared[i] = true;
        } else {
            try testing.expect(cleared[i]);
            try testing.expectEqualStrings("/usr/sbin/nft -f /etc/nftables.d/zethro.nft", value);
            set[i] = true;
        }
    }
    try testing.expect(cleared[0] and cleared[1] and set[0] and set[1]);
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

/// The state the hardening part finds once done: the proc group, the PAM lines, the masks.
fn hardened(t: *fake.Root) !void {
    try t.write("etc/group", "proc:x:996:\n");
    for (hardening.pam_lines) |l| try t.write(l[0], l[1]);
    var all: std.Io.Writer.Allocating = .init(t.ctx.arena);
    for (hardening.pam_lines) |l| try all.writer.print("{s}\n", .{l[1]});
    try t.write("etc/pam.d/common-auth", all.written());
    try t.fake.answer("systemctl is-enabled ", "masked\n");
}

test "apply: each file checked by its consumer, then nftables enabled and loaded; check holds" {
    var t = try fake.Root.init();
    defer t.deinit();
    try hardened(t);
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(t.fake.called("nft -c -f "));
    try testing.expect(t.fake.called("apt-config -c "));
    try testing.expect(t.fake.called("perl -c "));
    try testing.expect(try t.ctx.read(unit_dropin.path) != null);
    // CF-04: Debian's /etc/nftables.conf is not written.
    try testing.expect(try t.ctx.read("etc/nftables.conf") == null);
    try testing.expect(t.fake.called("systemctl daemon-reload"));
    try testing.expect(t.fake.called("systemctl enable nftables.service"));
    try testing.expect(t.fake.called("systemctl reload-or-restart nftables.service"));
    try t.fake.answer("systemctl is-enabled nftables.service", "enabled\n");
    try t.fake.answer("systemctl is-active nftables.service", "active\n");
    try testing.expect(try check(&t.ctx));
}

test "a ruleset nft rejects leaves the old file and the loaded rules" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write("etc/nftables.d/zethro.nft", "old\n");
    try t.fake.refuse("nft -c", "Error: syntax error");
    try testing.expectError(error.Invalid, apply(&t.ctx));
    try testing.expectEqualStrings("old\n", (try t.ctx.read("etc/nftables.d/zethro.nft")).?);
    try testing.expect(!t.fake.called("systemctl reload-or-restart"));
}
