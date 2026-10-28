// SPDX-License-Identifier: BSD-2-Clause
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
    try testing.expectEqual(@as(usize, 0), d.files.len);
    try testing.expectEqual(@as(usize, 0), d.enabled.len);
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

test "the keyring's source is a conffile, so a local change survives an upgrade" {
    const want = "/etc/apt/sources.list.d/zethro.sources\n";
    try testing.expectEqualStrings(want, mod.conffiles(.@"zethro-keyring"));
    try testing.expectEqualStrings("", mod.conffiles(.@"zethro-setup"));
}
