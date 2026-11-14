// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `run.zig` (08-pipeline sec. 4, ZU-01 to ZU-07), kept apart so each file
//! stays within STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const run = @import("run.zig");
const fake = @import("../setup/fake.zig");
const step = @import("../setup/step.zig");

const testing = std.testing;

fn has(text: []const u8, s: []const u8) bool {
    return std.mem.indexOf(u8, text, s) != null;
}

const zethro_sources =
    \\Types: deb
    \\URIs: http://10.0.2.100/
    \\Suites: zethro
    \\Components: main
    \\Signed-By: /usr/share/keyrings/zethro-archive-keyring.pgp
    \\
;

const fetched =
    \\Get:1 http://10.0.2.100 zethro InRelease [574 B]
    \\Get:2 http://10.0.2.100 zethro/main amd64 Packages [3,120 B]
    \\Ign:3 https://deb.debian.org/debian trixie InRelease
    \\Err:3 https://deb.debian.org/debian trixie InRelease
    \\  Temporary failure resolving 'deb.debian.org'
    \\Reading package lists...
    \\W: Failed to fetch https://deb.debian.org/debian/dists/trixie/InRelease
    \\
;

const status = "ii zethro-doctor 0.7.0\nii zethro-setup 0.7.0\nii zethro-update 0.7.0\n" ++
    "un zethro-theme \n";

const simulation =
    \\Inst zethro-setup [0.7.0] (0.7.0+t1 Zethro OS:zethro [amd64])
    \\Inst zethro-update [0.7.0] (0.7.0+t1 Zethro OS:zethro [amd64])
    \\Conf zethro-setup (0.7.0+t1 Zethro OS:zethro [amd64])
    \\
;

/// A 0.7.0 system with the zethro source, the repository answering, the test version in it.
fn system(t: *fake.Root) !void {
    try t.write("etc/apt/sources.list.d/zethro.sources", zethro_sources);
    try t.fake.answer("apt-get update", fetched);
    try t.fake.answer("dpkg-query -W -f ${db:Status-Abbrev} ${Package} ${Version}\\n", status);
    try t.fake.answer("apt-get -s full-upgrade", simulation);
    try t.fake.answer("dpkg-query -W -f ${Version} zethro-setup", "0.7.0+t1");
}

fn go(t: *fake.Root, mode: run.Mode) !struct { u8, []const u8 } {
    var out: Io.Writer.Allocating = .init(t.ctx.arena);
    const code = try run.main(&t.ctx, &out.writer, mode);
    return .{ code, out.written() };
}

test "mode: no argument updates, --undo undoes, anything else is refused" {
    try testing.expectEqual(run.Mode.update, run.mode(&.{}).?);
    try testing.expectEqual(run.Mode.undo, run.mode(&.{"--undo"}).?);
    try testing.expect(run.mode(&.{"--force"}) == null);
    try testing.expect(run.mode(&.{ "--undo", "x" }) == null);
}

test "changes: one per installed package, its old and new version; a removal is seen" {
    const new = "Inst zethro-keyring (0.7.0+t1 x)\n";
    const c = try run.changes(testing.allocator, simulation ++ new);
    defer testing.allocator.free(c.list);
    try testing.expectEqual(@as(usize, 3), c.list.len);
    try testing.expectEqualStrings("zethro-setup", c.list[0].name);
    try testing.expectEqualStrings("0.7.0", c.list[0].old);
    try testing.expectEqualStrings("0.7.0+t1", c.list[0].new);
    try testing.expectEqualStrings("none", c.list[2].old);
    try testing.expect(!c.removes);
    const r = try run.changes(testing.allocator, "Remv ifupdown [0.8]\n" ++ simulation);
    defer testing.allocator.free(r.list);
    try testing.expect(r.removes);
}

test "update: verified, unreachable Debian passed over, previous kept, setup, doctor, release" {
    var t = try fake.Root.init();
    defer t.deinit();
    try system(t);
    const code, const out = try go(t, .update);
    try testing.expectEqual(@as(u8, 0), code);
    try testing.expect(has(out, "zethro-update: release 0.7.0\n"));
    try testing.expect(has(out, "zethro-update: zethro source verified\n"));
    try testing.expect(has(out, "zethro-update: https://deb.debian.org/debian unreachable\n"));
    try testing.expect(has(out, "zethro-update: zethro-setup 0.7.0 -> 0.7.0+t1\n"));
    try testing.expect(std.mem.endsWith(u8, out, "zethro-update: done, release 0.7.0+t1\n"));
    // ZU-04: what was installed, before the upgrade; the package not installed is not kept.
    const previous = (try t.ctx.read(run.previous_path)).?;
    const kept = "zethro-doctor 0.7.0\nzethro-setup 0.7.0\nzethro-update 0.7.0\n";
    try testing.expectEqualStrings(kept, previous);
    try testing.expect(t.fake.called("apt-get full-upgrade -y -o Dpkg::Options::=--force-confold"));
    try testing.expect(t.fake.called("/usr/sbin/zethro-setup"));
    try testing.expect(t.fake.called("/usr/bin/zethro-doctor"));
    try testing.expectEqualStrings("0.7.0+t1\n", (try t.ctx.read(run.release_path)).?);
}

test "update: the release file, when present, names the current release (ZU-07)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try system(t);
    try t.write(run.release_path, "0.6.9\n");
    _, const out = try go(t, .update);
    try testing.expect(has(out, "zethro-update: release 0.6.9\n"));
}

test "update: a source without its key, or a repository not verified, installs nothing" {
    var t = try fake.Root.init();
    defer t.deinit();
    try system(t);
    const unsigned = try std.mem.replaceOwned(u8, t.ctx.arena, zethro_sources, "Signed-By", "X-By");
    try t.write("etc/apt/sources.list.d/zethro.sources", unsigned);
    const code, const out = try go(t, .update);
    try testing.expectEqual(@as(u8, 1), code);
    try testing.expect(has(out, "zethro-update: FAIL "));
    try testing.expect(!t.fake.called("apt-get full-upgrade -y"));
    for ([_][]const u8{
        "Err:1 http://10.0.2.100 zethro InRelease\n  is not signed\n",
        "Get:1 http://10.0.2.100 zethro InRelease\n" ++
            "W: GPG error: http://10.0.2.100 zethro InRelease: NO_PUBKEY 0123\n",
    }) |bad| {
        var u = try fake.Root.init();
        defer u.deinit();
        try system(u);
        try u.fake.answer("apt-get update", bad);
        const c2, _ = try go(u, .update);
        try testing.expectEqual(@as(u8, 1), c2);
        try testing.expect(!u.fake.called("apt-get full-upgrade -y"));
        try testing.expect(try u.ctx.read(run.previous_path) == null);
    }
}

test "update: a removal stops it; nothing to do is no change; a failing doctor is 1" {
    var t = try fake.Root.init();
    defer t.deinit();
    try system(t);
    try t.fake.answer("apt-get -s full-upgrade", "Remv ifupdown [0.8]\n" ++ simulation);
    const code, _ = try go(t, .update);
    try testing.expectEqual(@as(u8, 1), code);
    try testing.expect(!t.fake.called("apt-get full-upgrade -y"));
    try t.fake.answer("apt-get -s full-upgrade", "");
    const same, const out = try go(t, .update);
    try testing.expectEqual(@as(u8, 0), same);
    try testing.expect(std.mem.endsWith(u8, out, "zethro-update: no change\n"));
    try testing.expect(try t.ctx.read(run.previous_path) == null);
    // A failing apt shows its error lines (ZU-05).
    try t.fake.answer("apt-get -s full-upgrade", simulation);
    const err = "E: Failed to fetch http://10.0.2.100/pool/x.deb  400  Bad Request\n";
    try t.fake.on("apt-get full-upgrade -y", .{ .ok = false, .stdout = "", .stderr = err });
    const apt_failed, const apt_out = try go(t, .update);
    try testing.expectEqual(@as(u8, 1), apt_failed);
    const shown = "zethro-update: apt: E: Failed to fetch http://10.0.2.100/pool/x.deb";
    try testing.expect(has(apt_out, shown));
    try t.fake.on("apt-get full-upgrade -y", .{ .ok = true, .stdout = "", .stderr = "" });
    try t.fake.answer("apt-get -s full-upgrade", simulation);
    try t.fake.on("/usr/bin/zethro-doctor", .{ .ok = false, .stdout = "", .stderr = "" });
    const failing, _ = try go(t, .update);
    try testing.expectEqual(@as(u8, 1), failing);
}

test "undo: the recorded versions from the repository, setup, doctor, release; previous removed" {
    var t = try fake.Root.init();
    defer t.deinit();
    try system(t);
    try t.write(run.previous_path, "zethro-doctor 0.7.0\nzethro-setup 0.7.0\n");
    try t.fake.answer("dpkg-query -W -f ${Version} zethro-setup", "0.7.0");
    const code, const out = try go(t, .undo);
    try testing.expectEqual(@as(u8, 0), code);
    const install = "apt-get install -y --allow-downgrades -o Dpkg::Options::=--force-confold " ++
        "zethro-doctor=0.7.0 zethro-setup=0.7.0";
    try testing.expect(t.fake.called(install));
    try testing.expect(t.fake.called("/usr/sbin/zethro-setup"));
    try testing.expect(has(out, "zethro-update: undo: zethro-setup 0.7.0\n"));
    try testing.expect(std.mem.endsWith(u8, out, "zethro-update: done, release 0.7.0\n"));
    try testing.expect(try t.ctx.read(run.previous_path) == null);
    try testing.expectEqualStrings("0.7.0\n", (try t.ctx.read(run.release_path)).?);
}

test "undo: nothing recorded is nothing to undo; a bad line is refused" {
    var t = try fake.Root.init();
    defer t.deinit();
    try system(t);
    const code, const out = try go(t, .undo);
    try testing.expectEqual(@as(u8, 0), code);
    try testing.expect(has(out, "zethro-update: nothing to undo\n"));
    try t.write(run.previous_path, "zethro-setup 0.7.0; rm -rf /\n");
    const bad, _ = try go(t, .undo);
    try testing.expectEqual(@as(u8, 1), bad);
    try testing.expect(!t.fake.called("apt-get install"));
}

test "repoState: the zethro repository verified, unreachable or not verified (ZU-02)" {
    const uri = "http://10.0.2.100";
    try testing.expectEqual(run.RepoState.verified, run.repoState(fetched, uri));
    for ([_][]const u8{
        "Ign:1 http://10.0.2.100 zethro InRelease\n",
        "Err:1 http://10.0.2.100 zethro InRelease\n  Could not resolve '10.0.2.100'\n",
        "Err:1 http://10.0.2.100 zethro InRelease\n  404  Not Found [IP: 10.0.2.100 80]\n",
        "Err:1 http://10.0.2.100 zethro InRelease\n  Could not connect to 10.0.2.100:80\n",
        "",
    }) |out| try testing.expectEqual(run.RepoState.unreached, run.repoState(out, uri));
    for ([_][]const u8{
        "Err:1 http://10.0.2.100 zethro InRelease\n  is not signed\n",
        "Get:1 http://10.0.2.100 zethro InRelease\n" ++
            "W: GPG error: http://10.0.2.100 zethro InRelease: NO_PUBKEY 0123\n",
        "Err:1 http://10.0.2.100 zethro InRelease\n  Sub-process /usr/bin/sqv returned an " ++
            "error code (1), error message is: Missing key 0123, which is needed to verify " ++
            "signature.\n",
        "Get:1 http://10.0.2.100 zethro InRelease\nE: The repository 'http://10.0.2.100 " ++
            "zethro InRelease' is not signed.\n",
    }) |out| try testing.expectEqual(run.RepoState.unverified, run.repoState(out, uri));
}

test "update: unreachable is 4, not verified is 1, each named, nothing installed (ZU-01)" {
    const cases = [_]struct { []const u8, u8, []const u8 }{
        .{
            "Err:1 http://10.0.2.100 zethro InRelease\n  Temporary failure resolving 'x'\n",
            4,
            "zethro-update: the zethro repository is unreachable; nothing installed",
        },
        .{
            "Err:1 http://10.0.2.100 zethro InRelease\n  is not signed\n",
            1,
            "zethro-update: the zethro repository is not verified; nothing installed",
        },
    };
    for (cases) |case| {
        var u = try fake.Root.init();
        defer u.deinit();
        try system(u);
        try u.fake.answer("apt-get update", case[0]);
        const code, const out = try go(u, .update);
        try testing.expectEqual(case[1], code);
        try testing.expect(has(out, case[2]));
        try testing.expect(!u.fake.called("apt-get full-upgrade -y"));
    }
}

test "update: a failed apt-get update stops it with apt's reason, nothing installed (ZU-02)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try system(t);
    const expired = "E: Release file for https://security.debian.org/debian-security/dists/" ++
        "trixie-security/InRelease is expired (invalid since 3d). Updates for this repository " ++
        "will not be applied.\n";
    const refused: step.Output = .{
        .ok = false,
        .code = 100,
        .stdout = fetched,
        .stderr = expired,
    };
    try t.fake.on("apt-get update", refused);
    const code, const out = try go(t, .update);
    try testing.expectEqual(@as(u8, 1), code);
    try testing.expect(has(out, "zethro-update: apt: E: Release file for https://security."));
    try testing.expect(has(out, "zethro-update: FAIL apt-get update\n"));
    try testing.expect(!t.fake.called("apt-get -s full-upgrade"));
}

test "mode: --help (05 DV-03)" {
    try testing.expectEqual(run.Mode.help, run.mode(&.{"--help"}).?);
}

test "update and undo: sync after the release file, before done (ZU-08)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try system(t);
    const code, const out = try go(t, .update);
    try testing.expectEqual(@as(u8, 0), code);
    try testing.expect(t.fake.called("sync"));
    try testing.expect(std.mem.endsWith(u8, out, "zethro-update: done, release 0.7.0+t1\n"));
    // The undo ends the same way.
    try t.write("var/lib/zethro/update/previous", "zethro-setup 0.7.0\n");
    try t.fake.answer("dpkg-query -W -f ${Version} zethro-setup", "0.7.0");
    const before = t.fake.calls.items.len;
    const code2, _ = try go(t, .undo);
    try testing.expectEqual(@as(u8, 0), code2);
    var synced = false;
    for (t.fake.calls.items[before..]) |c| {
        if (std.mem.startsWith(u8, c, "sync")) synced = true;
    }
    try testing.expect(synced);
}

test "update: the doctor's exit 0 and 2 end it as ok, 2 with its warning lines; 1 fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try system(t);
    const warn = "warn R-INST-05 root is not encrypted\n";
    const d2: step.Output = .{ .ok = false, .code = 2, .stdout = warn, .stderr = "" };
    try t.fake.on("/usr/bin/zethro-doctor", d2);
    const code, const out = try go(t, .update);
    try testing.expectEqual(@as(u8, 0), code);
    try testing.expect(has(out, warn));
    try testing.expect(std.mem.endsWith(u8, out, "zethro-update: done, release 0.7.0+t1\n"));
    const d1: step.Output = .{ .ok = false, .code = 1, .stdout = "", .stderr = "" };
    try t.fake.on("/usr/bin/zethro-doctor", d1);
    const failing, _ = try go(t, .update);
    try testing.expectEqual(@as(u8, 1), failing);
}
