// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `resources.zig` (R-BASE-03; 09-testing sec. 5), kept apart so each file stays
//! within STANDARD CS-04.

const std = @import("std");
const mod = @import("resources.zig");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;
const fake = @import("../../setup/fake.zig");

const testing = std.testing;

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

const meminfo = "MemTotal:        8131624 kB\nMemFree:         7000000 kB\n" ++
    "MemAvailable:    7900000 kB\n";
/// A server at 2 GiB, its smallest cell: 226 MiB in use.
const meminfo_2g = "MemTotal:        2000000 kB\nMemFree:         1700000 kB\n" ++
    "MemAvailable:    1768376 kB\n";
const df = "Type    Used\next4 1500000000\nvfat 6000000\ntmpfs 900000000000\n";

test "limits of R-BASE-03 per edition" {
    try testing.expectEqual(@as(u64, 384), mod.limits(.server).memory_mib);
    try testing.expectEqual(@as(u64, 2560), mod.limits(.server).disk_mib);
    try testing.expectEqual(@as(u64, 800), mod.limits(.desktop).memory_mib);
    try testing.expectEqual(@as(u64, 6144), mod.limits(.desktop).disk_mib);
    try testing.expectEqual(@as(u64, 2048), mod.limits(.server).cell_mib);
    // D10.12 item 7: the desktop's figure on hardware; none measured for the server.
    try testing.expectEqual(@as(?u64, 1300), mod.limits(.desktop).hardware_mib);
    try testing.expectEqual(@as(?u64, null), mod.limits(.server).hardware_mib);
    try testing.expectEqual(@as(u64, 8192), mod.limits(.desktop).cell_mib);
}

test "server: memory and disk within the limits; tmpfs does not count" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try t.write("proc/meminfo", meminfo_2g);
    try t.fake.answer("df --local", df);
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 2), r.count(.ok));
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqualStrings("memory in use 226 MiB, within 384 MiB", r.lines.items[1].text);
}

test "server: memory over 384 MiB or disk over 2560 MiB fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try t.write("proc/meminfo", "MemTotal: 2000000 kB\nMemAvailable: 1500000 kB\n");
    try t.fake.answer("df --local", "Type Used\next4 2800000000\n");
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 2), r.count(.fail));
}

test "the test image's pool is not counted, and the line says so" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try t.write("proc/meminfo", meminfo);
    try t.write("var/lib/zethro/pool/x.deb", "");
    try t.fake.answer("df --local", "Type Used\next4 2800000000\n");
    try t.fake.answer("du -s -B1 -x -- ", "300000000\t/var/lib/zethro/pool\n");
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqualStrings(
        "disk in use 2384 MiB, within 2560 MiB, without the test pool of 286 MiB",
        r.lines.items[0].text,
    );
}

test "a swap file is not counted, as the swap volume of the default entries is not (IN-18)" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try t.write("proc/meminfo", meminfo);
    try t.write("proc/swaps", "Filename Type Size Used Priority\n" ++
        "/swapfile file 2097148 0 -2\n/dev/vda5 partition 1000000 0 -3\n");
    try t.fake.answer("df --local", "Type Used\next4 4400000000\n");
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqualStrings(
        "disk in use 2148 MiB, within 2560 MiB, without the swap file of 2047 MiB",
        r.lines.items[0].text,
    );
}

test "server above its smallest cell: the memory reported with its figure, not judged" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try t.write("proc/meminfo", "MemTotal: 8131624 kB\nMemAvailable: 7700000 kB\n");
    try t.fake.answer("df --local", df);
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqual(@as(usize, 1), r.count(.skip));
    try testing.expectEqualStrings(
        "memory in use 421 MiB, not judged: the limit of 384 MiB holds up to 2048 MiB",
        r.lines.items[1].text,
    );
}

test "parentOf: the parent's pid from /proc/<pid>/stat, a name with spaces and parentheses" {
    try testing.expectEqual(@as(?u32, 77), mod.parentOf("123 (zethro-doctor) S 77 123 1"));
    try testing.expectEqual(@as(?u32, 9), mod.parentOf("5 (a (b) c) R 9 5 5"));
    try testing.expectEqual(@as(?u32, null), mod.parentOf("5 zethro-doctor"));
}

test "under zethro-update: disk checked, idle use not measured, either edition" {
    for ([_]step.Edition{ .server, .desktop }) |e| {
        var t = try fake.Root.init();
        defer t.deinit();
        t.ctx.edition = e;
        try t.write("proc/meminfo", meminfo_2g);
        try t.write("proc/self/stat", "123 (zethro-doctor) S 77 123 123 0 -1");
        try t.write("proc/77/comm", "zethro-update\n");
        try t.fake.answer("df --local", df);
        var r = report(t);
        try mod.resources(&t.ctx, &r);
        try testing.expectEqual(@as(usize, 1), r.count(.ok));
        try testing.expectEqual(@as(usize, 1), r.count(.skip));
        const want = "idle use not measured: after an update";
        try testing.expectEqualStrings(want, r.lines.items[1].text);
    }
}

test "under another parent the idle use is measured" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try t.write("proc/meminfo", meminfo_2g);
    try t.write("proc/self/stat", "123 (zethro-doctor) S 77 123 123 0 -1");
    try t.write("proc/77/comm", "sudo\n");
    try t.fake.answer("df --local", df);
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 2), r.count(.ok));
}

test "desktop without a session: disk checked, idle use skipped" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    try t.write("proc/meminfo", meminfo);
    try t.fake.answer("df --local", df);
    try t.fake.answer("loginctl list-sessions", "c1 110 lightdm seat0 900 greeter - no -\n");
    try t.fake.answer("loginctl show-session c1", "Type=x11\nClass=greeter\n");
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.ok));
    try testing.expectEqual(@as(usize, 1), r.count(.skip));
}

test "desktop with an x11 session: memory, disk and CPU measured" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    try t.write("proc/meminfo", meminfo);
    try t.write("proc/1/stat", "1 (systemd) S 0 1 1 0 -1 4194560 1 1 0 0 50 20 0 0 20 0 1 0\n");
    try t.fake.answer("df --local", df);
    try t.fake.answer("loginctl list-sessions", "2 1000 tester seat0 1234 user tty7 no -\n");
    try t.fake.answer("loginctl show-session 2", "Type=x11\nClass=user\n");
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 3), r.count(.ok));
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
}

/// A desktop on hardware, 16 GiB, with `used` MiB in use.
fn hardware(t: *fake.Root, used_mib: u64) !void {
    t.ctx.edition = .desktop;
    const total_kb = 16 * 1024 * 1024;
    var buf: [128]u8 = undefined;
    const info = try std.fmt.bufPrint(&buf, "MemTotal: {d} kB\nMemAvailable: {d} kB\n", .{
        total_kb, total_kb - used_mib * 1024,
    });
    try t.write("proc/meminfo", info);
    try t.write("proc/1/stat", "1 (systemd) S 0 1 1 0 -1 4194560 1 1 0 0 50 20 0 0 20 0 1 0\n");
    try t.fake.answer("df --local", df);
    try t.fake.answer("loginctl list-sessions", "2 1000 tester seat0 1234 user tty7 no -\n");
    try t.fake.answer("loginctl show-session 2", "Type=x11\nClass=user\n");
}

test "desktop on hardware: the memory judged against 1300 MiB, 1267 within (D10.12 item 7)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try hardware(t, 1267);
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqual(@as(usize, 0), r.count(.skip));
    try testing.expect(r.has(.ok, "memory in use 1267 MiB, within 1300 MiB (hardware)"));
}

test "desktop on hardware: over 1300 MiB fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try hardware(t, 1400);
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expect(r.has(.fail, "memory in use 1400 MiB, over 1300 MiB (hardware)"));
}

test "desktop: a CPU sample with no process fails rather than passes" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    try t.write("proc/meminfo", meminfo);
    try t.fake.answer("df --local", df);
    try t.fake.answer("loginctl list-sessions", "2 1000 tester seat0 1234 user tty7 no -\n");
    try t.fake.answer("loginctl show-session 2", "Type=x11\nClass=user\n");
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.fail));
    try testing.expectEqualStrings("no process could be sampled", r.lines.items[2].text);
}

test "the doctor's own resident memory is not counted (R-BASE-03)" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    // 400 MiB in use, of which the doctor holds 30 MiB: 370 MiB, within 384 MiB.
    try t.write("proc/meminfo", "MemTotal: 2000000 kB\nMemAvailable: 1590400 kB\n");
    try t.write("proc/self/status", "Name:\tzethro-doctor\nRssAnon:\t   30720 kB\n");
    try t.fake.answer("df --local", df);
    var r = report(t);
    try mod.resources(&t.ctx, &r);
    try testing.expectEqualStrings("memory in use 370 MiB, within 384 MiB", r.lines.items[1].text);
}

test "settle: the wait until 60 seconds after boot" {
    try testing.expectEqual(@as(u64, 48), mod.settle("12.31 20.10\n"));
    try testing.expectEqual(@as(u64, 0), mod.settle("60.00 20.10\n"));
    try testing.expectEqual(@as(u64, 0), mod.settle("3600.5 1.0\n"));
    try testing.expectEqual(@as(u64, 60), mod.settle("garbage"));
}

test "share: percent of one CPU over the window" {
    try testing.expectEqual(@as(u64, 0), mod.share(100, 100, 10));
    try testing.expectEqual(@as(u64, 2), mod.share(100, 120, 10));
    try testing.expectEqual(@as(u64, 3), mod.share(100, 130, 10));
    try testing.expectEqual(@as(u64, 0), mod.share(130, 100, 10));
    try testing.expectEqual(@as(u64, 0), mod.share(0, 500, 0));
}

test "parseStat: utime and stime after the last parenthesis" {
    const p = mod.parseStat("42 (a (b) c) S 1 42 42 0 -1 0 0 0 0 0 7 5 0 0 20 0 1 0\n").?;
    try testing.expectEqual(@as(u64, 12), p.ticks);
    try testing.expectEqualStrings("a (b) c", p.name);
    try testing.expect(mod.parseStat("42 (x) S 1") == null);
    try testing.expect(mod.parseStat("garbage") == null);
}

test "commandLine: arguments joined by spaces, at most 200 bytes, a kernel thread without" {
    var buf: [mod.cmdline_max]u8 = undefined;
    const py = "/usr/bin/python3\x00/usr/lib/x/applet.py\x00--quiet\x00";
    try testing.expectEqualStrings(
        "/usr/bin/python3 /usr/lib/x/applet.py --quiet",
        mod.commandLine(&buf, py),
    );
    try testing.expectEqualStrings("no command line", mod.commandLine(&buf, ""));
    try testing.expectEqualStrings("no command line", mod.commandLine(&buf, "\x00"));
    const long: [300]u8 = @splat('a');
    try testing.expectEqual(@as(usize, 200), mod.commandLine(&buf, &long).len);
    // A control byte other than the separator is shown as `?`, so the report stays one line.
    try testing.expectEqualStrings("sh -c a?b", mod.commandLine(&buf, "sh\x00-c\x00a\nb"));
}

test "the matrix's disk claims are the doctor's disk limits (09-testing MX-07)" {
    const cells = @import("../../cells.zig");
    try testing.expectEqual(mod.limits(.server).disk_mib, cells.disk_limit_mib.get(.server));
    try testing.expectEqual(mod.limits(.desktop).disk_mib, cells.disk_limit_mib.get(.desktop));
}

test "btimeOf: the boot's time of /proc/stat (09 sec. 5)" {
    const stat = "cpu  1 2 3\nintr 5\nctxt 9\nbtime 1793404800\nprocesses 77\n";
    try testing.expectEqual(@as(?i64, 1793404800), mod.btimeOf(stat));
    try testing.expectEqual(@as(?i64, null), mod.btimeOf("cpu 1\n"));
}

test "updatedThisBoot: the release file written after the boot (D10.1 decision 2)" {
    try testing.expect(mod.updatedThisBoot(1793404900, 1793404800));
    try testing.expect(!mod.updatedThisBoot(1793404700, 1793404800));
}
