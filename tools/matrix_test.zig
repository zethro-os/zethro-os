// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `matrix.zig` (09-testing sec. 3), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const mod = @import("matrix.zig");
const parseArgs = mod.parseArgs;
const passphraseOf = mod.passphraseOf;
const sumsLookup = mod.sumsLookup;
const qemu = @import("qemu.zig");

const testing = std.testing;

const base_args = [_][]const u8{
    "--cell",     "stock-uefi",
    "--expect",   "tests/matrix/stock-uefi.expect",
    "--image",    "/srv/images/stock.iso",
    "--sha256",   "c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92",
    "--firmware", "uefi",
    "--cpus",     "2",
    "--memory",   "2048",
    "--disk",     "16",
    "--out",      "zig-out/test",
    "--run",      "/store/zethro/cache/run",
};

fn withArg(comptime name: []const u8, value: []const u8) [base_args.len][]const u8 {
    var a = base_args;
    for (0..a.len / 2) |i| {
        if (std.mem.eql(u8, a[2 * i], name)) a[2 * i + 1] = value;
    }
    return a;
}

test "parseArgs accepts a complete cell" {
    const c = try parseArgs(&base_args);
    try testing.expectEqualStrings("stock-uefi", c.name);
    try testing.expectEqual(qemu.Firmware.uefi, c.firmware);
    try testing.expectEqual(@as(u8, 2), c.cpus);
    try testing.expectEqual(@as(u32, 2048), c.memory_mib);
    try testing.expectEqual(@as(u8, 0xc9), c.sha256.hex[0]);
    try testing.expect(c.ssh == null);
}

test "parseArgs refuses bad values" {
    const bad = [_]struct { []const u8, []const u8 }{
        .{ "--cell", "Stock" },
        .{ "--cell", "a/b" },
        .{ "--image", "/srv/a,file=/etc/shadow" },
        .{ "--image", "-drive" },
        .{ "--image", "/srv/\x1b.iso" },
        .{ "--expect", "" },
        .{ "--sha256", "c998" },
        .{ "--sha256", "C998FE73CA8DBCE235F189A2A92873BF0A8F70B0982F361629A18A0F38B6FE92" },
        .{ "--firmware", "coreboot" },
        .{ "--cpus", "0" },
        .{ "--cpus", "65" },
        .{ "--cpus", "two" },
        .{ "--memory", "128" },
        .{ "--disk", "0" },
        .{ "--out", "zig-out/a,b" },
    };
    for (bad) |b| {
        var a = base_args;
        for (0..a.len / 2) |i| {
            if (std.mem.eql(u8, a[2 * i], b[0])) a[2 * i + 1] = b[1];
        }
        try testing.expectError(error.BadValue, parseArgs(&a));
    }
}

test "parseArgs refuses unknown, missing and repeated options" {
    try testing.expectError(
        error.UnknownOption,
        parseArgs(&(base_args ++ [_][]const u8{ "--net", "user" })),
    );
    try testing.expectError(error.MissingValue, parseArgs(&(base_args ++ [_][]const u8{"--cpus"})));
    try testing.expectError(error.MissingOption, parseArgs(base_args[2..]));
    try testing.expectError(
        error.Repeated,
        parseArgs(&(base_args ++ [_][]const u8{ "--cpus", "4" })),
    );
}

test "parseArgs takes the SSH options as a group" {
    const ssh = [_][]const u8{ "--key", "zig-out/test/key", "--port", "10022", "--user", "zethro" };
    const c = try parseArgs(&(base_args ++ ssh));
    try testing.expectEqual(@as(u16, 10022), c.ssh.?.port);
    try testing.expectError(error.MissingOption, parseArgs(&(base_args ++ ssh[0..2].*)));
    try testing.expectError(error.BadValue, parseArgs(&(base_args ++ [_][]const u8{
        "--key", "k", "--port", "22", "--user", "zethro",
    })));
    try testing.expectError(error.BadValue, parseArgs(&(base_args ++ [_][]const u8{
        "--key", "k", "--port", "10022", "--user", "root;id",
    })));
}

test "parseArgs: --repo and --serve together, absolute, with the SSH options (MX-09)" {
    const ssh = [_][]const u8{ "--key", "k", "--port", "10022", "--user", "tester" };
    const both = [_][]const u8{ "--repo", "/w/zig-out/test-repo", "--serve", "/w/bin/repo-serve" };
    const c = try parseArgs(&(base_args ++ ssh ++ both));
    try testing.expectEqualStrings("/w/zig-out/test-repo", c.repo.?.dir);
    try testing.expectEqualStrings("/w/bin/repo-serve", c.repo.?.serve);
    try testing.expect((try parseArgs(&(base_args ++ ssh))).repo == null);
    try testing.expectError(error.MissingOption, parseArgs(&(base_args ++ ssh ++ both[0..2].*)));
    try testing.expectError(error.MissingOption, parseArgs(&(base_args ++ both)));
    // One word of QEMU's option each: no comma, no space, no relative path.
    for ([_][]const u8{ "/w/a,b", "/w/a b", "zig-out/test-repo", "/w/../x" }) |bad| {
        const args_bad = [_][]const u8{ "--repo", bad, "--serve", "/w/bin/repo-serve" };
        try testing.expectError(error.BadValue, parseArgs(&(base_args ++ ssh ++ args_bad)));
    }
}

test "parseArgs: --guest, an address of QEMU's user network, with the SSH options" {
    const ssh = [_][]const u8{ "--key", "k", "--port", "10023", "--user", "tester" };
    const c = try parseArgs(&(base_args ++ ssh ++ [_][]const u8{ "--guest", "10.0.2.20" }));
    try testing.expectEqualStrings("10.0.2.20", c.ssh.?.guest.?);
    try testing.expect((try parseArgs(&(base_args ++ ssh))).ssh.?.guest == null);
    // The gateway, the name server, outside the network, or more than an address.
    for ([_][]const u8{
        "10.0.2.2", "10.0.2.3", "10.0.2.0",   "10.0.2.255",   "10.0.3.20",  "10.0.2.020",
        "10.0.2.",  "10.0.2.x", "10.0.2.256", "10.0.2.20:22", "10.0.2.20-",
    }) |g| try testing.expectError(
        error.BadValue,
        parseArgs(&(base_args ++ ssh ++ [_][]const u8{ "--guest", g })),
    );
    // Without SSH there is nothing to forward.
    try testing.expectError(
        error.MissingOption,
        parseArgs(&(base_args ++ [_][]const u8{ "--guest", "10.0.2.20" })),
    );
}

test "parseArgs takes a sums file in place of the checksum, never both" {
    var a = base_args;
    a[6] = "--sums";
    a[7] = "zig-out/test/image.iso.sha256";
    const c = try parseArgs(&a);
    try testing.expectEqualStrings("zig-out/test/image.iso.sha256", c.sha256.sums);
    try testing.expectError(
        error.BadValue,
        parseArgs(&(base_args ++ [_][]const u8{ "--sums", "x.sha256" })),
    );
    try testing.expectError(
        error.MissingOption,
        parseArgs(&(base_args[0..6].* ++ base_args[8..].*)),
    );
}

test "sumsLookup finds the image's line of a sha256sum file" {
    const sums =
        \\c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92  zethro-test.iso
        \\0000000000000000000000000000000000000000000000000000000000000000  other.iso
        \\
    ;
    const hex = sumsLookup(sums, "/srv/cache/zethro-test.iso").?;
    try testing.expectEqualStrings(
        "c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92",
        hex,
    );
    try testing.expect(sumsLookup(sums, "missing.iso") == null);
    try testing.expect(sumsLookup("c998  zethro.iso\n", "zethro.iso") == null);
}

test "parseArgs takes a cell timeout in seconds" {
    try testing.expect((try parseArgs(&base_args)).timeout_s == null);
    const c = try parseArgs(&(base_args ++ [_][]const u8{ "--timeout", "900" }));
    try testing.expectEqual(@as(?u32, 900), c.timeout_s);
    for ([_][]const u8{ "0", "3601", "15m" }) |bad|
        try testing.expectError(
            error.BadValue,
            parseArgs(&(base_args ++ [_][]const u8{ "--timeout", bad })),
        );
}

test "parseArgs: one disk by default, two for a screenshot cell (MX-16)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    try testing.expectEqual(@as(u8, 1), (try parseArgs(&base_args)).disks);
    const two = base_args ++ [_][]const u8{ "--disks", "2" };
    try testing.expectEqual(@as(u8, 2), (try parseArgs(&two)).disks);
    for ([_][]const u8{ "0", "3" }) |n| {
        const bad = base_args ++ [_][]const u8{ "--disks", n };
        try testing.expectError(error.BadValue, parseArgs(&bad));
    }
}

test "parseArgs: no USB controller by default, QEMU's xhci for the options cell (MX-17)" {
    try testing.expectEqual(qemu.Usb.none, (try parseArgs(&base_args)).usb);
    const xhci = base_args ++ [_][]const u8{ "--usb", "xhci" };
    try testing.expectEqual(qemu.Usb.xhci, (try parseArgs(&xhci)).usb);
    const bad = base_args ++ [_][]const u8{ "--usb", "ehci" };
    try testing.expectError(error.BadValue, parseArgs(&bad));
}

test "parseArgs takes the run directory of the throwaway disk, an absolute path" {
    const c = try parseArgs(&base_args);
    try testing.expectEqualStrings("/store/zethro/cache/run", c.run);
    for ([_][]const u8{ "zig-out/run", "/a,b", "" }) |bad|
        try testing.expectError(error.BadValue, parseArgs(&withArg("--run", bad)));
    try testing.expectError(error.MissingOption, parseArgs(base_args[0 .. base_args.len - 2]));
}

test "parseArgs takes the passphrase file of an encrypted cell (09-testing sec. 3, unlock)" {
    try testing.expect((try parseArgs(&base_args)).passphrase == null);
    const c = try parseArgs(&(base_args ++ [_][]const u8{
        "--passphrase", "/store/zethro/cache/test-key-server/passphrase",
    }));
    try testing.expectEqualStrings(
        "/store/zethro/cache/test-key-server/passphrase",
        c.passphrase.?,
    );
    try testing.expectError(
        error.BadValue,
        parseArgs(&(base_args ++ [_][]const u8{ "--passphrase", "a b" })),
    );
}

test "passphraseOf: the file's one line of letters and digits, 24 to 64 of them" {
    try testing.expectEqualStrings(
        "0123456789abcdef01234567",
        try passphraseOf("0123456789abcdef01234567\n"),
    );
    try testing.expectEqualStrings(
        "0123456789abcdef01234567",
        try passphraseOf("0123456789abcdef01234567"),
    );
    const bad = [_][]const u8{
        "",
        "short\n",
        "0123456789abcdef0123456 7\n",
        "0123456789abcdef01234567\n\n",
        "0123456789abcdef01234567;\n",
        "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0\n",
    };
    for (bad) |b| try testing.expectError(error.BadValue, passphraseOf(b));
}
