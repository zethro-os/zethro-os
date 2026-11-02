// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `image.zig` (03-installer sec. 1, 08-pipeline sec. 2), kept apart so each
//! file stays within STANDARD CS-04.

const std = @import("std");
const mod = @import("image.zig");
const pkglist = @import("pkglist.zig");
const Map = mod.Map;
const Variant = mod.Variant;
const outputName = mod.outputName;
const parseArgs = mod.parseArgs;
const poolNames = mod.poolNames;
const variantOf = mod.variantOf;
const xorrisoArgv = mod.xorrisoArgv;

const testing = std.testing;

const good_args = [_][]const u8{
    "--base",     "/srv/iso/debian-13.0.0-amd64-DVD-1.iso",
    "--sha256",   "c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92",
    "--cache",    "/srv/cache",
    "--edition",  "server",
    "--version",  "0.1",
    "--variant",  "product",
    "--root",     ".",
    "--setup",    "zig-out/pkg/zethro-setup_0.1.0_amd64.deb",
    "--doctor",   "zig-out/pkg/zethro-doctor_0.1.0_amd64.deb",
    "--examples", "zig-out/pkg/zethro-examples_0.1.0_all.deb",
    "--keyring",  "zig-out/pkg/zethro-keyring_0.1.0_all.deb",
    "--update",   "zig-out/pkg/zethro-update_0.1.0_amd64.deb",
    "--skin",     "zig-out/installer-skin",
    "--di",       "zig-out/bin/zethro-di",
    "--docs",     "zig-out/pkg/zethro-doc_0.1.0_all.deb",
    "--verify",   "zig-out/pkg/zethro-verify_0.1.0_amd64.deb",
};

fn withArg(name: []const u8, value: []const u8) [good_args.len][]const u8 {
    var a = good_args;
    for (0..a.len / 2) |i| {
        if (std.mem.eql(u8, a[2 * i], name)) a[2 * i + 1] = value;
    }
    return a;
}

test "parseArgs: the theme package with the desktop, never with the server" {
    try testing.expectError(error.MissingOption, parseArgs(&(good_args ++ [_][]const u8{
        "--theme", "zig-out/pkg/zethro-theme_0.1.0_all.deb",
    })));
    const desktop = withArg("--edition", "desktop");
    try testing.expectError(error.MissingOption, parseArgs(&desktop));
    const o = try parseArgs(&(desktop ++ [_][]const u8{
        "--theme", "zig-out/pkg/zethro-theme_0.1.0_all.deb",
    }));
    try testing.expectEqualStrings("zig-out/pkg/zethro-theme_0.1.0_all.deb", o.theme.?);
}

test "parseArgs: the examples package on both editions (05-shell-tools DV-01)" {
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings("zig-out/pkg/zethro-examples_0.1.0_all.deb", o.examples);
    try testing.expectError(error.MissingOption, parseArgs(good_args[0 .. good_args.len - 6]));
}

test "parseArgs: the documents package on both editions (05-shell-tools DV-06)" {
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings("zig-out/pkg/zethro-doc_0.1.0_all.deb", o.docs);
    try testing.expectError(error.MissingOption, parseArgs(good_args[0 .. good_args.len - 2]));
}

test "parseArgs: the keyring package on every image (08-pipeline RP-02)" {
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings("zig-out/pkg/zethro-keyring_0.1.0_all.deb", o.keyring);
    var without: [good_args.len - 2][]const u8 = undefined;
    var n: usize = 0;
    for (0..good_args.len / 2) |i| {
        if (std.mem.eql(u8, good_args[2 * i], "--keyring")) continue;
        without[n] = good_args[2 * i];
        without[n + 1] = good_args[2 * i + 1];
        n += 2;
    }
    try testing.expectError(error.MissingOption, parseArgs(&without));
    try testing.expectError(error.BadValue, parseArgs(&withArg("--keyring", "a,b")));
}

test "parseArgs: the verifier on every image (08-pipeline RP-10)" {
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings("zig-out/pkg/zethro-verify_0.1.0_amd64.deb", o.verify);
    try testing.expectError(error.BadValue, parseArgs(&withArg("--verify", "a b")));
    try testing.expectError(error.MissingOption, parseArgs(good_args[0 .. good_args.len - 2]));
}

test "parseArgs: the updater on every image (08-pipeline sec. 4)" {
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings("zig-out/pkg/zethro-update_0.1.0_amd64.deb", o.update);
    try testing.expectError(error.BadValue, parseArgs(&withArg("--update", "a b")));
}

test "parseArgs: the installer skin and zethro-di (03-installer IN-11, IN-12)" {
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings("zig-out/installer-skin", o.skin);
    try testing.expectEqualStrings("zig-out/bin/zethro-di", o.di);
    try testing.expectError(error.MissingOption, parseArgs(good_args[0 .. good_args.len - 2]));
    try testing.expectError(error.BadValue, parseArgs(&withArg("--skin", "a b")));
}

test "parseArgs accepts a complete build" {
    const o = try parseArgs(&good_args);
    try testing.expectEqual(pkglist.Edition.server, o.edition);
    try testing.expectEqual(Variant.product, o.variant);
    try testing.expectEqualStrings("0.1", o.version);
    try testing.expectEqual(@as(u8, 0xc9), o.sha256[0]);
    const test_image = withArg("--variant", "test") ++ [_][]const u8{
        "--encrypt", "no", "--network", "dhcp",
    };
    try testing.expectEqual(Variant.testing, (try parseArgs(&test_image)).variant);
}

test "parseArgs refuses bad values and missing options" {
    const bad = [_][2][]const u8{
        .{ "--edition", "core" },
        .{ "--version", "0.1;x" },
        .{ "--version", "1" },
        .{ "--version", "0.1.0" },
        .{ "--variant", "debug" },
        .{ "--base", "/srv/a,b.iso" },
        .{ "--cache", "-x" },
        .{ "--sha256", "c998" },
    };
    for (bad) |b| try testing.expectError(error.BadValue, parseArgs(&withArg(b[0], b[1])));
    try testing.expectError(error.MissingOption, parseArgs(good_args[2..]));
    try testing.expectError(
        error.UnknownOption,
        parseArgs(&(good_args ++ [_][]const u8{ "--net", "x" })),
    );
}

test "outputName follows PB-04, marks test images" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings(
        "zethro-os-0.1-server-amd64.iso",
        try outputName(arena.allocator(), o),
    );
    // 09-testing MX-13: a test image by its variant, which only a test image takes.
    const test_args = withArg("--variant", "test") ++ [_][]const u8{
        "--encrypt", "yes", "--network", "dhcp",
    };
    const t = try parseArgs(&test_args);
    try testing.expectEqualStrings(
        "zethro-os-0.1-server-amd64-test-encrypted-dhcp.iso",
        try outputName(arena.allocator(), t),
    );
    try testing.expect(t.encrypt.? and !t.static.?);
    const plain = withArg("--variant", "test") ++ [_][]const u8{
        "--encrypt", "no", "--network", "static",
    };
    const p = try parseArgs(&plain);
    try testing.expectEqualStrings(
        "zethro-os-0.1-server-amd64-test-plain-static.iso",
        try outputName(arena.allocator(), p),
    );
    try testing.expectEqualStrings("plain-static", (try variantOf(arena.allocator(), p)).?);
    try testing.expectError(error.MissingOption, parseArgs(&withArg("--variant", "test")));
    const product_variant = good_args ++ [_][]const u8{ "--encrypt", "yes", "--network", "dhcp" };
    try testing.expectError(error.BadValue, parseArgs(&product_variant));
    const maybe = [_][]const u8{ "--encrypt", "maybe", "--network", "dhcp" };
    const bad = withArg("--variant", "test") ++ maybe;
    try testing.expectError(error.BadValue, parseArgs(&bad));
}

test "the options variant of MX-17: a plain DHCP server test image with --options yes" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const args = withArg("--variant", "test") ++ [_][]const u8{
        "--encrypt", "no", "--network", "dhcp", "--options", "yes",
    };
    const o = try parseArgs(&args);
    try testing.expect(o.options);
    try testing.expectEqualStrings("plain-dhcp-options", (try variantOf(arena.allocator(), o)).?);
    try testing.expectEqualStrings(
        "zethro-os-0.1-server-amd64-test-plain-dhcp-options.iso",
        try outputName(arena.allocator(), o),
    );
    const no = withArg("--variant", "test") ++ [_][]const u8{
        "--encrypt", "no", "--network", "dhcp", "--options", "no",
    };
    try testing.expect(!(try parseArgs(&no)).options);
    // A product image takes no options.
    const product = good_args ++ [_][]const u8{ "--options", "yes" };
    try testing.expectError(error.BadValue, parseArgs(&product));
}

test "poolNames reads the quoted listing of xorriso" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const names = try poolNames(arena.allocator(),
        \\'/pool/main/c/curl/curl_8.14.1-2_amd64.deb'
        \\'/pool/main/n/nano/nano_8.4-1_amd64.deb'
        \\'/pool/main/x/bad/Bad;x_1_amd64.deb'
        \\
    );
    try testing.expect(names.contains("curl"));
    try testing.expect(names.contains("nano"));
    try testing.expectEqual(@as(u32, 2), names.count());
}

test "xorrisoArgv replays the base boot records and maps the stage tree" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const argv = try xorrisoArgv(arena.allocator(), "/srv/base.iso", "/srv/cache/out.iso", &.{
        .{ .from = "/srv/cache/stage/preseed", .to = "/preseed" },
        .{ .from = "/srv/cache/stage/grub.cfg", .to = "/boot/grub/grub.cfg" },
    }, null);
    const want = [_][]const u8{
        "xorriso",                   "-indev",              "/srv/base.iso",
        "-outdev",                   "/srv/cache/out.iso",  "-boot_image",
        "any",                       "replay",              "-map",
        "/srv/cache/stage/preseed",  "/preseed",            "-map",
        "/srv/cache/stage/grub.cfg", "/boot/grub/grub.cfg",
    };
    try testing.expectEqual(want.len, argv.len);
    for (want, argv) |a, b| try testing.expectEqualStrings(a, b);
}

test "xorrisoArgv with the commit date: every mapped path dated by it (08-pipeline PB-01)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const maps = [_]Map{
        .{ .from = "/srv/cache/stage/preseed", .to = "/preseed" },
        .{ .from = "/srv/cache/stage/zethro", .to = "/zethro" },
    };
    const argv = try xorrisoArgv(arena.allocator(), "/b.iso", "/o.iso", &maps, "1792800000");
    const tail = [_][]const u8{ "-alter_date_r", "b", "=1792800000", "/preseed", "/zethro", "--" };
    try testing.expectEqual(8 + 6 + tail.len, argv.len);
    for (tail, argv[argv.len - tail.len ..]) |a, b| try testing.expectEqualStrings(a, b);
}
