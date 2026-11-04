// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `pkg.zig` (08-pipeline sec. 3, RP-01), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const mod = @import("pkg.zig");
const Package = mod.Package;
const control = mod.control;
const debName = mod.debName;
const parseArgs = mod.parseArgs;
const spec = mod.spec;

const testing = std.testing;

const good = [_][]const u8{
    "--name",    "zethro-doctor",
    "--exe",     "zig-out/bin/zethro-doctor",
    "--root",    ".",
    "--version", "0.1.0",
    "--out",     "zig-out/pkg",
};

test "parseArgs: a known package, a Debian version, safe paths" {
    const o = try parseArgs(&good);
    try testing.expectEqual(Package.@"zethro-doctor", o.name);
    try testing.expectEqualStrings("0.1.0", o.version);
    try testing.expectEqualStrings("zig-out/pkg", o.out);
    var bad = good;
    bad[1] = "zethro-other";
    try testing.expectError(error.BadValue, parseArgs(&bad));
    bad = good;
    bad[7] = "0.1 0";
    try testing.expectError(error.BadValue, parseArgs(&bad));
    bad = good;
    bad[9] = "zig-out/pkg;rm";
    try testing.expectError(error.BadValue, parseArgs(&bad));
    try testing.expectError(error.MissingOption, parseArgs(good[2..]));
}

test "control names the package, its version, amd64, the public identity" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try control(&out.writer, .@"zethro-setup", "0.1.0");
    const c = out.written();
    for ([_][]const u8{
        "Package: zethro-setup\n",
        "Version: 0.1.0\n",
        "Architecture: amd64\n",
        "Maintainer: Zethro OS <zethro.nest@gmail.com>\n",
        "Depends: apt, dpkg\n",
        "Description: ",
    }) |want| try testing.expect(std.mem.indexOf(u8, c, want) != null);
    try testing.expect(std.mem.endsWith(u8, c, "\n"));
    var doc: Io.Writer.Allocating = .init(testing.allocator);
    defer doc.deinit();
    try control(&doc.writer, .@"zethro-doctor", "0.1.0");
    try testing.expect(std.mem.indexOf(u8, doc.written(), "Package: zethro-doctor\n") != null);
}

test "zethro-update: its binary alone, amd64, after apt and the doctor (08 sec. 4)" {
    const u = [_][]const u8{
        "--name",    "zethro-update", "--exe", "zig-out/bin/zethro-update", "--root", ".",
        "--version", "0.7.0+t1",      "--out", "zig-out/test-next",
    };
    const o = try parseArgs(&u);
    try testing.expectEqual(Package.@"zethro-update", o.name);
    try testing.expectEqualStrings("0.7.0+t1", o.version);
    try testing.expectError(error.BadValue, parseArgs(u[0..2] ++ u[4..]));
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try control(&out.writer, .@"zethro-update", "0.7.0");
    try testing.expect(std.mem.indexOf(u8, out.written(), "Architecture: amd64\n") != null);
    const deps = "Depends: apt, zethro-setup, zethro-doctor, zethro-keyring\n";
    try testing.expect(std.mem.indexOf(u8, out.written(), deps) != null);
}

test "specs: the setup unit enabled by a link; the doctor is its binary alone" {
    const s = spec(.@"zethro-setup");
    try testing.expectEqualStrings("conf/systemd/zethro-setup.service", s.files[0].from);
    try testing.expectEqualStrings("zethro-setup.service", s.enabled[0]);
    const d = spec(.@"zethro-doctor");
    try testing.expectEqual(@as(usize, 0), d.enabled.len);
    // 05 ZW-01, D10.7: the doctor in /usr/bin; zethro a link to it; the old path a link.
    try testing.expectEqualStrings("usr/bin", mod.exeDir(.@"zethro-doctor"));
    try testing.expectEqualStrings("usr/sbin", mod.exeDir(.@"zethro-setup"));
    try testing.expectEqualStrings("usr/bin/zethro", d.links[0][0]);
    try testing.expectEqualStrings("zethro-doctor", d.links[0][1]);
    try testing.expectEqualStrings("usr/sbin/zethro-doctor", d.links[1][0]);
    try testing.expectEqualStrings("../bin/zethro-doctor", d.links[1][1]);
}

test "manual pages: one per command, in the package that ships it (05 DV-03)" {
    const want = [_]struct { mod.Package, []const u8 }{
        .{ .@"zethro-doctor", "usr/share/man/man1/zethro.1" },
        .{ .@"zethro-doctor", "usr/share/man/man1/zethro-doctor.1" },
        .{ .@"zethro-setup", "usr/share/man/man8/zethro-setup.8" },
        .{ .@"zethro-update", "usr/share/man/man8/zethro-update.8" },
        .{ .@"zethro-verify", "usr/share/man/man1/zethro-verify.1" },
    };
    for (want) |w| {
        const found = for (spec(w[0]).files) |f| {
            if (std.mem.eql(u8, f.to, w[1])) break f.mode == 0o644;
        } else false;
        try testing.expect(found);
    }
}

test "changelog: the releases up to the version, newest first, Debian's format (RP-08)" {
    const releases = [_]mod.Release{
        .{ .version = "1.0.1", .increments = "D10.5, D10.6" },
        .{ .version = "1.0.0", .increments = "D10.1, D10.2, D10.3, D10.4" },
    };
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    try mod.changelog(&w.writer, .@"zethro-setup", "1.0.1", &releases, 1793404800);
    try testing.expectEqualStrings(
        \\zethro-setup (1.0.1) zethro; urgency=medium
        \\
        \\  * D10.5, D10.6
        \\
        \\ -- Geo <zethro.nest@gmail.com>  Sat, 31 Oct 2026 00:00:00 +0000
        \\
        \\zethro-setup (1.0.0) zethro; urgency=medium
        \\
        \\  * D10.1, D10.2, D10.3, D10.4
        \\
        \\ -- Geo <zethro.nest@gmail.com>  Sat, 31 Oct 2026 00:00:00 +0000
        \\
    , w.written());
    var one: std.Io.Writer.Allocating = .init(testing.allocator);
    defer one.deinit();
    try mod.changelog(&one.writer, .@"zethro-doctor", "1.0.0", &releases, 1793404800);
    try testing.expect(std.mem.indexOf(u8, one.written(), "1.0.1") == null);
    // RP-07: the update cell's test version takes its release's entry.
    var next: std.Io.Writer.Allocating = .init(testing.allocator);
    defer next.deinit();
    try mod.changelog(&next.writer, .@"zethro-setup", "1.0.1+t1", &releases, 1793404800);
    try testing.expect(std.mem.startsWith(
        u8,
        next.written(),
        "zethro-setup (1.0.1+t1) zethro; urgency=medium\n\n  * D10.5, D10.6\n",
    ));
    var none: std.Io.Writer.Allocating = .init(testing.allocator);
    defer none.deinit();
    const unknown = mod.changelog(&none.writer, .@"zethro-doctor", "2.0.0", &releases, 0);
    try testing.expectError(error.UnknownRelease, unknown);
}

test "the committed conf/releases.zon names this tree's version (RP-08)" {
    const releases = try mod.parseReleases(testing.allocator, @embedFile("conf_releases"));
    defer testing.allocator.free(releases);
    try testing.expect(releases.len >= 2);
    try testing.expectEqualStrings("1.0.0", releases[releases.len - 1].version);
}

test "the theme: a tree, no binary, architecture all" {
    const theme = [_][]const u8{
        "--name", "zethro-theme", "--tree", "zig-out/theme", "--root", ".", "--version", "0.1.0",
        "--out",  "zig-out/pkg",
    };
    const o = try parseArgs(&theme);
    try testing.expectEqualStrings("zig-out/theme", o.tree.?);
    try testing.expect(o.exe == null);
    const no_version = theme[2..4] ++ theme[0..2] ++ theme[4..6];
    try testing.expectError(error.MissingOption, parseArgs(no_version));
    var both = good ++ [_][]const u8{ "--tree", "zig-out/theme" };
    try testing.expectError(error.MissingOption, parseArgs(&both));
    both[1] = "zethro-theme";
    try testing.expectError(error.BadValue, parseArgs(&both));
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try control(&out.writer, .@"zethro-theme", "0.1.0");
    try testing.expect(std.mem.indexOf(u8, out.written(), "Architecture: all\n") != null);
    const depends = "Depends: papirus-icon-theme, orchis-gtk-theme\n";
    try testing.expect(std.mem.indexOf(u8, out.written(), depends) != null);
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const name = try debName(a.allocator(), .@"zethro-theme", "0.1.0");
    try testing.expectEqualStrings("zethro-theme_0.1.0_all.deb", name);
}

test "the examples: the four files of DV-01, no binary, no tree, architecture all" {
    const ex = [_][]const u8{
        "--name", "zethro-examples", "--root", ".", "--version", "0.1.0", "--out", "zig-out/pkg",
    };
    const o = try parseArgs(&ex);
    try testing.expect(o.exe == null and o.tree == null);
    const with_exe = ex ++ [_][]const u8{ "--exe", "zig-out/bin/x" };
    try testing.expectError(error.BadValue, parseArgs(&with_exe));
    const s = spec(.@"zethro-examples");
    try testing.expectEqual(@as(usize, 4), s.files.len);
    for (s.files) |f| {
        try testing.expect(std.mem.startsWith(u8, f.from, "examples/"));
        try testing.expect(std.mem.startsWith(u8, f.to, "usr/share/zethro/examples/"));
        try testing.expectEqual(@as(std.posix.mode_t, 0o644), f.mode);
    }
    try testing.expectEqualStrings("all", s.arch);
}

test "debName follows Debian's file naming" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    try testing.expectEqualStrings(
        "zethro-doctor_0.1.0_amd64.deb",
        try debName(a.allocator(), .@"zethro-doctor", "0.1.0"),
    );
}

test "the keyring: its public key and the address, no binary, architecture all (RP-02)" {
    const key = "zig-out/keyring/zethro-archive-keyring.pgp";
    const url = "https://repo.zethro.invalid/";
    const k = [_][]const u8{
        "--name", "zethro-keyring", "--root", ".", "--version", "0.7.0", "--out", "zig-out/pkg",
        "--key",  key,              "--url",  url,
    };
    const o = try parseArgs(&k);
    try testing.expectEqualStrings("zig-out/keyring/zethro-archive-keyring.pgp", o.key.?);
    try testing.expectEqualStrings("https://repo.zethro.invalid/", o.url.?);
    // Both or neither, and only for the keyring.
    try testing.expectError(error.MissingOption, parseArgs(k[0..10]));
    try testing.expectError(error.MissingOption, parseArgs(k[0..8] ++ k[10..12]));
    var bad_url = k;
    bad_url[11] = "https://repo.zethro.invalid";
    try testing.expectError(error.BadValue, parseArgs(&bad_url));
    const doctor_key = good ++ [_][]const u8{ "--key", "k.pgp", "--url", "http://10.0.2.100/" };
    try testing.expectError(error.BadValue, parseArgs(&doctor_key));
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try control(&out.writer, .@"zethro-keyring", "0.7.0");
    try testing.expect(std.mem.indexOf(u8, out.written(), "Architecture: all\n") != null);
    try testing.expect(std.mem.indexOf(u8, out.written(), "Package: zethro-keyring\n") != null);
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const name = try debName(a.allocator(), .@"zethro-keyring", "0.7.0");
    try testing.expectEqualStrings("zethro-keyring_0.7.0_all.deb", name);
}

test "zethro-verify: its own package, a binary in /usr/bin and a page, no dependency (RP-10)" {
    const o = try parseArgs(&.{
        "--name", "zethro-verify", "--root", ".",                         "--version", "1.0.2",
        "--out",  "zig-out/pkg",   "--exe",  "zig-out/bin/zethro-verify",
    });
    try testing.expectEqualStrings("zig-out/bin/zethro-verify", o.exe.?);
    try testing.expectEqualStrings("usr/bin", mod.exeDir(.@"zethro-verify"));
    try testing.expectEqualStrings("amd64", spec(.@"zethro-verify").arch);
    try testing.expectError(error.BadValue, parseArgs(&.{
        "--name", "zethro-verify", "--root", ".", "--version", "1.0.2", "--out", "zig-out/pkg",
    }));
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try control(&out.writer, .@"zethro-verify", "1.0.2");
    try testing.expect(std.mem.indexOf(u8, out.written(), "Architecture: amd64\n") != null);
    try testing.expect(std.mem.indexOf(u8, out.written(), "Depends:") == null);
    // The keyring is as it was: no binary, architecture all (RP-02).
    try testing.expectEqualStrings("all", spec(.@"zethro-keyring").arch);
}

test "the keyring's source is a conffile, so a local change survives an upgrade" {
    const want = "/etc/apt/sources.list.d/zethro.sources\n";
    try testing.expectEqualStrings(want, mod.conffiles(.@"zethro-keyring"));
    try testing.expectEqualStrings("", mod.conffiles(.@"zethro-setup"));
}

test "the setup unit: before the greeter, one plain line on the screen while it runs (04 LY-08)" {
    const u = @embedFile("conf_setup_unit");
    const has = struct {
        fn f(part: []const u8) bool {
            return std.mem.indexOf(u8, u, part) != null;
        }
    }.f;
    try testing.expect(has("Before=systemd-user-sessions.service display-manager.service\n"));
    const pm = "/usr/bin/plymouth display-message --text=";
    try testing.expect(has("ExecStartPre=-" ++ pm ++ "\"Setting up Zethro OS, please wait\"\n"));
    try testing.expect(has("ExecStopPost=-" ++ pm ++ "\"\"\n"));
    try testing.expect(has("ExecStart=/usr/sbin/zethro-setup\n"));
    // The line comes before the tool, and what it prints still reaches the console.
    const pre = std.mem.indexOf(u8, u, "ExecStartPre").?;
    try testing.expect(pre < std.mem.indexOf(u8, u, "ExecStart=/usr").?);
    try testing.expect(has("StandardOutput=journal+console\n"));
}

test "the setup package ships the greeter's end script, 0755 (04 LY-10)" {
    var found = false;
    for (spec(.@"zethro-setup").files) |f| {
        if (!std.mem.eql(u8, f.to, "usr/lib/zethro/greeter-end")) continue;
        found = true;
        try testing.expectEqualStrings("conf/lightdm/greeter-end.sh", f.from);
        try testing.expectEqual(@as(std.posix.mode_t, 0o755), f.mode);
    }
    try testing.expect(found);
    const t = @embedFile("conf_greeter_end");
    try testing.expect(std.mem.startsWith(u8, t, "#!/bin/sh\n"));
    try testing.expect(std.mem.indexOf(u8, t, "loginctl terminate-user lightdm") != null);
    // The login is never held: the work is a background job, and the script returns at once.
    try testing.expect(std.mem.indexOf(u8, t, "sleep 5") != null);
    try testing.expect(std.mem.indexOf(u8, t, ") >/dev/null 2>&1 &\n") != null);
    try testing.expect(std.mem.endsWith(u8, t, "exit 0\n"));
}
