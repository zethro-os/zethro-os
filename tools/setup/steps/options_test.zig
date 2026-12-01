// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of the step `options` (03-installer ST-16; 07-security HD-04, HD-15, HD-16),
//! kept apart so each file stays within STANDARD CS-04.

const std = @import("std");
const step = @import("../step.zig");
const options = @import("options.zig");
const choices = @import("../choices.zig");
const fake = @import("../fake.zig");

const testing = std.testing;

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

/// `auditctl -l` as auditd lists the baseline once it is loaded.
fn listed(t: *fake.Root) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(t.ctx.arena);
    for (options.audit_keys) |k| try out.writer.print("-w /etc/x -p wa -k {s}\n", .{k});
    return out.written();
}

test "no option: nothing to do, nothing done" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try testing.expect(try options.check(&t.ctx));
    try options.apply(&t.ctx);
    try testing.expect(!t.fake.called("systemctl mask"));
    try testing.expect(try t.ctx.read(options.audit_rules.path) == null);
    try testing.expect(try t.ctx.read(options.strict_rules.path) == null);
}

test "usbguard: Debian's package writes the policy; the step only enables its service" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    try t.write(choices.path, "usbguard\n");
    try t.write("sys/bus/usb/devices/usb1", "");
    try testing.expect(!try options.check(&t.ctx));
    try options.apply(&t.ctx);
    try testing.expect(t.fake.called("systemctl enable --now usbguard.service"));
    // V, usbguard 1.1.3+ds-3 postinst: no file of Zethro's beside Debian's policy.
    try testing.expect(try t.ctx.read("etc/usbguard/rules.conf") == null);
    try testing.expect(try step.current(&t.ctx, options.usbguard_dropin));
    try t.fake.answer("systemctl is-enabled usbguard.service", "enabled\n");
    try t.fake.answer("systemctl is-active usbguard.service", "active\n");
    try testing.expect(try options.check(&t.ctx));
}

test "usbguard without a USB bus: the drop-in skips the unit, enabled is enough (ST-16)" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try t.write(choices.path, "usbguard\n");
    try t.fake.answer("systemctl is-enabled usbguard.service", "enabled\n");
    try t.fake.answer("systemctl is-active usbguard.service", "inactive\n");
    // Without the drop-in the step is not settled, the service being enabled or not.
    try testing.expect(!try options.check(&t.ctx));
    try options.apply(&t.ctx);
    try testing.expect(!t.fake.called("systemctl enable --now usbguard.service"));
    try testing.expect(t.fake.called("systemctl enable usbguard.service"));
    const dropin = (try t.ctx.read(options.usbguard_dropin.path)).?;
    try testing.expect(has(dropin, "[Unit]\nConditionPathIsDirectory=/sys/bus/usb/devices\n"));
    try testing.expect(try options.check(&t.ctx));
    try testing.expectEqualStrings(
        "etc/systemd/system/usbguard.service.d/zethro.conf",
        options.usbguard_dropin.path,
    );
}

test "auditd: the baseline file, loaded by augenrules, every key listed" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try t.write(choices.path, "auditd\n");
    try testing.expect(!try options.check(&t.ctx));
    try t.fake.answer("auditctl -l", try listed(t));
    try options.apply(&t.ctx);
    try testing.expect(try t.ctx.read(options.audit_rules.path) != null);
    try testing.expect(t.fake.called("augenrules --load"));
    try testing.expect(t.fake.called("systemctl enable --now auditd.service"));
    try t.fake.answer("systemctl is-enabled auditd.service", "enabled\n");
    try t.fake.answer("systemctl is-active auditd.service", "active\n");
    try testing.expect(try options.check(&t.ctx));
    // A key auditd does not list fails the apply and the check.
    try t.fake.answer("auditctl -l", "No rules\n");
    try testing.expect(!try options.check(&t.ctx));
    try t.ctx.root.deleteFile(t.ctx.io, options.audit_rules.path);
    try testing.expectError(error.AuditRulesNotLoaded, options.apply(&t.ctx));
}

test "strict: the rules checked by nft, the ruleset reloaded, SSH stopped and masked" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try t.write(choices.path, "strict\n");
    try testing.expect(!try options.check(&t.ctx));
    try options.apply(&t.ctx);
    try testing.expect(t.fake.called("nft -c -f "));
    try testing.expect(try t.ctx.read(options.strict_rules.path) != null);
    try testing.expect(t.fake.called("systemctl reload-or-restart nftables.service"));
    try testing.expect(t.fake.called("systemctl disable --now ssh.service ssh.socket"));
    try testing.expect(t.fake.called("systemctl mask ssh.service ssh.socket"));
    try t.fake.answer("systemctl is-enabled ssh.", "masked\n");
    try testing.expect(try options.check(&t.ctx));
}

test "strict no longer named: its file removed, the ruleset reloaded, SSH back" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try step.install(&t.ctx, options.strict_rules);
    try t.fake.answer("systemctl is-enabled ssh.", "masked\n");
    try testing.expect(!try options.check(&t.ctx));
    try options.apply(&t.ctx);
    try testing.expect(try t.ctx.read(options.strict_rules.path) == null);
    try testing.expect(t.fake.called("systemctl reload-or-restart nftables.service"));
    try testing.expect(t.fake.called("systemctl unmask ssh.service ssh.socket"));
    try testing.expect(t.fake.called("systemctl enable --now ssh.service"));
}

test "without the strict profile's file, masked SSH is the administrator's and stays" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try t.fake.answer("systemctl is-enabled ssh.", "masked\n");
    try testing.expect(try options.check(&t.ctx));
    try options.apply(&t.ctx);
    try testing.expect(!t.fake.called("systemctl unmask"));
    try testing.expect(!t.fake.called("systemctl enable"));
}

test "a file outside the allow-list fails the step before anything changes" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    try t.write(choices.path, "strict\n");
    try testing.expectError(error.BadOptions, options.check(&t.ctx));
    try testing.expectError(error.BadOptions, options.apply(&t.ctx));
    try testing.expect(!t.fake.called("systemctl"));
}

test "the audit baseline of HD-15: its watches and syscalls, a key on each rule" {
    const r = options.audit_rules.body;
    for ([_][]const u8{
        "-w /etc/passwd -p wa -k zethro-identity",
        "-w /etc/shadow -p wa -k zethro-identity",
        "-w /etc/sudoers.d/ -p wa -k zethro-sudo",
        "-w /etc/ssh/sshd_config.d/ -p wa -k zethro-ssh",
        "-w /etc/nftables.d/ -p wa -k zethro-firewall",
        "-w /etc/zethro/ -p wa -k zethro-config",
        "-w /etc/localtime -p wa -k zethro-time",
        "-a always,exit -F arch=b64 -S init_module,finit_module,delete_module -k zethro-modules",
        "-a always,exit -F arch=b32 -S init_module,finit_module,delete_module -k zethro-modules",
        "-a always,exit -F arch=b64 -S clock_settime,settimeofday -k zethro-time",
        "-F arch=b64 -S mount,umount2 -F auid>=1000 -F auid!=unset -k zethro-mount",
        "-F arch=b64 -S execve -F euid=0 -F auid>=1000 -F auid!=unset -k zethro-root",
    }) |want| if (!has(r, want)) {
        std.debug.print("missing: {s}\n", .{want});
        return error.Missing;
    };
    // timesyncd calls adjtimex at every adjustment; Debian's file keeps -D, -b and -f.
    try testing.expect(!has(r, "adjtimex"));
    try testing.expect(!has(r, "\n-D") and !has(r, "\n-b ") and !has(r, "\n-e "));
    var lines = std.mem.splitScalar(u8, r, '\n');
    while (lines.next()) |l| if (l.len > 0 and l[0] == '-')
        try testing.expect(has(l, " -k zethro-"));
    try testing.expectEqualStrings("etc/audit/rules.d/50-zethro.rules", options.audit_rules.path);
}

test "the strict profile of HD-16: SSH's chain emptied, outbound updates, DNS and time only" {
    const s = options.strict_rules.body;
    for ([_][]const u8{
        "table inet zethro {",
        "chain ssh {",
        "chain strict_output {",
        "type filter hook output priority filter; policy drop;",
        "ct state established,related accept",
        "oif \"lo\" accept",
        "udp sport 68 udp dport 67 accept",
        "udp sport 546 udp dport 547 accept",
        "icmpv6 type { nd-router-solicit, nd-neighbor-solicit, nd-neighbor-advert } accept",
        "icmpv6 type mld2-listener-report accept",
        "meta skuid \"systemd-resolve\" udp dport 53 accept",
        "meta skuid \"systemd-resolve\" tcp dport { 53, 853 } accept",
        "meta skuid \"systemd-timesync\" udp dport 123 accept",
        "meta skuid { \"_apt\", \"root\" } tcp dport { 80, 443 } accept",
        "limit rate 5/minute log prefix \"zethro-drop-out \"",
        "\nflush chain inet zethro ssh\n",
    }) |want| if (!has(s, want)) {
        std.debug.print("missing: {s}\n", .{want});
        return error.Missing;
    };
    try testing.expect(!has(s, "dport 22"));
    try testing.expect(!has(s, "flush ruleset"));
    try testing.expectEqualStrings("etc/nftables.d/zethro-strict.nft", options.strict_rules.path);
}

test "the apt step installs the packages of the chosen options, the doctor counts them" {
    // 02-base PK-06: names() is the list the apt step installs and R-BASE-02 checks.
    const apt = @import("apt.zig");
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    t.ctx.firmware = .uefi;
    const before = try apt.names(&t.ctx);
    for (before) |n| try testing.expect(!std.mem.eql(u8, n, "usbguard"));
    try t.write(choices.path, "usbguard\nauditd\nstrict\n");
    const after = try apt.names(&t.ctx);
    try testing.expectEqual(before.len + 2, after.len);
    try testing.expectEqualStrings("usbguard", after[after.len - 2]);
    try testing.expectEqualStrings("auditd", after[after.len - 1]);
    // R-RT-01: bpftool is on the server list, so on both editions.
    var bpftool = false;
    for (before) |n| bpftool = bpftool or std.mem.eql(u8, n, "bpftool");
    try testing.expect(bpftool);
}
