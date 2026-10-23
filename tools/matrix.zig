// SPDX-License-Identifier: BSD-2-Clause
//! QEMU matrix runner (09-testing sec. 2 and 3): one run is one cell, one emulator, one
//! expectation file, one verdict. This file validates the cell; `qemu.zig` builds the
//! argument vectors and `runner.zig` runs them.
//!
//! The emulator, `qemu-img` and `ssh` are started by argument vector, never through a shell
//! (STANDARD ZT-03, SC-05). Every option is checked by allow-list before use (ZT-04); paths
//! are limited to `[A-Za-z0-9/._+-]`, so no comma reaches QEMU's option parser. The image is
//! verified against its SHA-256 before it is booted (SC-07). The runner writes only under
//! its output directory (SC-11).
//!
//! Exit status: 0 passed, 1 failed, 2 could not run (kernel 04-build-test sec. 7.3); a cell
//! that could not run is never reported as passed.

const std = @import("std");
const runner = @import("runner.zig");
const args = @import("args.zig");
const qemu = @import("qemu.zig");
const host = @import("host.zig");

pub const Cell = qemu.Cell;

pub const ArgError = args.Error;

const Opt = enum {
    cell,
    expect,
    image,
    sha256,
    sums,
    firmware,
    cpus,
    memory,
    disk,
    out,
    run,
    timeout,
    key,
    port,
    user,
    passphrase,
    guest,
};

const usage =
    \\usage: matrix --cell NAME --expect FILE --image ISO (--sha256 HEX | --sums FILE)
    \\              --firmware uefi|bios
    \\              --cpus N --memory MIB --disk GIB --out DIR --run TMPFS-DIR
    \\              [--timeout SECONDS]
    \\              [--key FILE --port N --user NAME [--guest 10.0.2.N]] [--passphrase FILE]
    \\
;

/// Parses and validates `--name value` pairs; `argv` excludes the program name. Required:
/// cell, expect, image, sha256 or sums (one of them), firmware, cpus, memory (MiB), disk
/// (GiB), out, run (an absolute path). Optional: timeout (seconds, 1 to 3600). Optional as
/// a group: key, port, user for the SSH phase, with guest, the address it reaches.
pub fn parseArgs(argv: []const []const u8) ArgError!Cell {
    const raw = try args.pairs(Opt, argv);
    var ssh_given: u8 = 0;
    for ([_]Opt{ .key, .port, .user }) |o| ssh_given += @intFromBool(raw.get(o) != null);
    if (ssh_given != 0 and ssh_given != 3) return error.MissingOption;
    if (ssh_given == 0 and raw.get(.guest) != null) return error.MissingOption;
    const sha, const sums = .{ raw.get(.sha256), raw.get(.sums) };
    if (sha != null and sums != null) return error.BadValue;
    return .{
        .name = try args.name(try args.need(raw.get(.cell))),
        .expect = try args.path(try args.need(raw.get(.expect))),
        .image = try args.path(try args.need(raw.get(.image))),
        .sha256 = if (sums) |f| .{ .sums = try args.path(f) } else .{
            .hex = try args.sha256(try args.need(sha)),
        },
        .firmware = try args.oneOf(qemu.Firmware, try args.need(raw.get(.firmware))),
        .cpus = try args.int(u8, try args.need(raw.get(.cpus)), 1, 64),
        .memory_mib = try args.int(u32, try args.need(raw.get(.memory)), 256, 65536),
        .disk_gib = try args.int(u16, try args.need(raw.get(.disk)), 1, 1024),
        .out = try args.path(try args.need(raw.get(.out))),
        .run = try absolute(try args.path(try args.need(raw.get(.run)))),
        .timeout_s = if (raw.get(.timeout)) |t| try args.int(u32, t, 1, 3600) else null,
        .passphrase = if (raw.get(.passphrase)) |p| try args.path(p) else null,
        .ssh = if (ssh_given == 0) null else .{
            .key = try args.path(raw.get(.key).?),
            .port = try args.int(u16, raw.get(.port).?, 1024, 65535),
            .user = try args.user(raw.get(.user).?),
            .guest = if (raw.get(.guest)) |g| try guestAddress(g) else null,
        },
    };
}

/// 09-testing MX-08: a host address of QEMU's user network 10.0.2.0/24, written plainly, not
/// its gateway (.2) or name server (.3), so it is one field of the `hostfwd` option.
fn guestAddress(g: []const u8) ArgError![]const u8 {
    const prefix = "10.0.2.";
    if (!std.mem.startsWith(u8, g, prefix)) return error.BadValue;
    const digits = g[prefix.len..];
    if (digits.len == 0 or digits.len > 3) return error.BadValue;
    if (digits.len > 1 and digits[0] == '0') return error.BadValue;
    for (digits) |c| if (!std.ascii.isDigit(c)) return error.BadValue;
    const n = std.fmt.parseUnsigned(u8, digits, 10) catch return error.BadValue;
    if (n < 4 or n == 255) return error.BadValue;
    return g;
}

/// An absolute path without `..`, so `host.fsTypeOf` reads it as written.
fn absolute(p: []const u8) ArgError![]const u8 {
    if (p[0] != '/' or std.mem.indexOf(u8, p, "..") != null) return error.BadValue;
    return p;
}

/// The hex digest on the line of `sums` (sha256sum format) that names the image's file
/// name, or null. The digest is checked by `args.sha256` before use.
pub fn sumsLookup(sums: []const u8, image: []const u8) ?[]const u8 {
    const name = std.fs.path.basename(image);
    var it = std.mem.splitScalar(u8, sums, '\n');
    while (it.next()) |line| {
        const sep = std.mem.indexOf(u8, line, "  ") orelse continue;
        if (sep == 64 and std.mem.eql(u8, line[sep + 2 ..], name)) return line[0..sep];
    }
    return null;
}

/// The passphrase in the file of `--passphrase`: one line of 24 to 64 letters and digits,
/// the form the image builder writes (03-installer IN-06), so it is one line on the console.
pub fn passphraseOf(text: []const u8) ArgError![]const u8 {
    const p = if (std.mem.endsWith(u8, text, "\n")) text[0 .. text.len - 1] else text;
    if (p.len < 24 or p.len > 64) return error.BadValue;
    for (p) |c| if (!std.ascii.isAlphanumeric(c)) return error.BadValue;
    return p;
}

/// The image's SHA-256, given or from the line of the sums file that names the image.
fn readSha256(io: std.Io, arena: std.mem.Allocator, cell: Cell) ![32]u8 {
    switch (cell.sha256) {
        .hex => |h| return h,
        .sums => |f| {
            const text = try std.Io.Dir.cwd().readFileAlloc(io, f, arena, .limited(1 << 16));
            return args.sha256(sumsLookup(text, cell.image) orelse return error.NoLineForImage);
        },
    }
}

/// The passphrase of an encrypted cell, from the file `--passphrase` named, or null.
fn readPassphrase(io: std.Io, arena: std.mem.Allocator, cell: Cell) !?[]const u8 {
    const f = cell.passphrase orelse return null;
    return try passphraseOf(try std.Io.Dir.cwd().readFileAlloc(io, f, arena, .limited(128)));
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    const cell = parseArgs(argv[1..]) catch |err| {
        try w.print("could not run: {t}\n{s}", .{ err, usage });
        try w.flush();
        return 2;
    };
    const sha256 = readSha256(init.io, arena, cell) catch |err| {
        try w.print("could not run {s}: the image's SHA-256: {t}\n", .{ cell.name, err });
        try w.flush();
        return 2;
    };
    const passphrase = readPassphrase(init.io, arena, cell) catch |err| {
        try w.print("could not run {s}: {s}: {t}\n", .{ cell.name, cell.passphrase.?, err });
        try w.flush();
        return 2;
    };
    const work = try qemu.Work.init(arena, cell);
    const machine = host.probe(init.io);
    const status = try runner.run(init.gpa, arena, init.io, w, .{
        .name = cell.name,
        .expect = cell.expect,
        .image = cell.image,
        .sha256 = sha256,
        .out = cell.out,
        .qemu = try qemu.qemuArgv(arena, cell, work, machine),
        .ssh = if (cell.ssh) |s| try qemu.sshArgv(arena, s) else null,
        .vars = if (cell.firmware == .uefi) .{ .from = qemu.ovmf_vars, .to = work.vars } else null,
        .run = cell.run,
        .run_dir = work.run_dir,
        .disk = work.disk,
        .disk_gib = cell.disk_gib,
        .timeout_s = cell.timeout_s,
        .raw = work.raw,
        .log = work.log,
        .qemu_txt = work.qemu_txt,
        .qmp = work.qmp,
        .screen_stem = work.screen_stem,
        .passphrase = passphrase,
    });
    try w.flush();
    return status;
}

test {
    _ = runner;
    _ = @import("remote.zig");
    _ = args;
    _ = qemu;
    _ = @import("qmp.zig");
    _ = host;
    _ = @import("serial.zig");
    _ = @import("cleanup.zig");
}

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
