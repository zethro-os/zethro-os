// SPDX-License-Identifier: BSD-2-Clause
//! QEMU matrix runner (09-testing sec. 2 and 3): one run is one cell, one emulator, one
//! expectation file, one verdict.
//!
//! The emulator, `qemu-img` and `ssh` are started by argument vector, never through a shell
//! (HACKING ZT-03, SC-05). Every option is checked by allow-list before use (ZT-04); paths
//! may not contain a comma, which QEMU would read as an option separator. The image is
//! verified against its SHA-256 before it is booted (SC-07). The runner writes only under
//! its output directory (SC-11).
//!
//! Exit status: 0 passed, 1 failed, 2 could not run (kernel 04-build-test sec. 7.3); a cell
//! that could not run is never reported as passed.

const std = @import("std");
const expect = @import("expect.zig");

/// Firmware of the Debian `ovmf` package: Secure Boot code with Microsoft's keys enrolled
/// in the variable store, so Debian's signed shim boots as on real machines (09 sec. 2).
pub const ovmf_code = "/usr/share/OVMF/OVMF_CODE_4M.secboot.fd";
pub const ovmf_vars = "/usr/share/OVMF/OVMF_VARS_4M.ms.fd";

pub const Firmware = enum { uefi, bios };

pub const Ssh = struct { key: []const u8, port: u16, user: []const u8 };

/// One validated matrix cell. Slices borrow from the argument vector.
pub const Cell = struct {
    name: []const u8,
    expect: []const u8,
    image: []const u8,
    sha256: [32]u8,
    firmware: Firmware,
    cpus: u8,
    memory_mib: u32,
    disk_gib: u16,
    out: []const u8,
    ssh: ?Ssh,
};

pub const ArgError = error{ UnknownOption, MissingValue, MissingOption, Repeated, BadValue };

/// Parses and validates `--name value` pairs; `args` excludes the program name. Required:
/// cell, expect, image, sha256, firmware, cpus, memory (MiB), disk (GiB), out. Optional as
/// a group: key, port, user for the SSH phase.
pub fn parseArgs(args: []const []const u8) ArgError!Cell {
    _ = args;
    return error.MissingOption;
}

/// Files of one run under `out`, named after the cell.
pub const Work = struct {
    raw: []const u8,
    log: []const u8,
    vars: []const u8,
    disk: []const u8,
    qemu_txt: []const u8,

    pub fn init(arena: std.mem.Allocator, cell: Cell) !Work {
        _ = arena;
        _ = cell;
        return error.OutOfMemory;
    }
};

/// The emulator's argument vector; allocated in `arena`.
pub fn qemuArgv(arena: std.mem.Allocator, cell: Cell, work: Work) ![]const []const u8 {
    _ = arena;
    _ = cell;
    _ = work;
    return &.{};
}

/// The argument vector that runs `zethro-doctor` in the guest; allocated in `arena`.
pub fn sshArgv(arena: std.mem.Allocator, ssh: Ssh) ![]const []const u8 {
    _ = arena;
    _ = ssh;
    return &.{};
}

/// True when the text of `/proc/<pid>/stat` shows a process that has ended (zombie or
/// dead). The state follows the last `)`, since the command name may contain one.
pub fn statEnded(stat: []const u8) bool {
    _ = stat;
    return false;
}

pub fn main(init: std.process.Init) !u8 {
    _ = init;
    return 2;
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
    try testing.expectEqual(Firmware.uefi, c.firmware);
    try testing.expectEqual(@as(u8, 2), c.cpus);
    try testing.expectEqual(@as(u32, 2048), c.memory_mib);
    try testing.expectEqual(@as(u8, 0xc9), c.sha256[0]);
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
    try testing.expectError(error.UnknownOption, parseArgs(&(base_args ++ [_][]const u8{ "--net", "user" })));
    try testing.expectError(error.MissingValue, parseArgs(&(base_args ++ [_][]const u8{"--cpus"})));
    try testing.expectError(error.MissingOption, parseArgs(base_args[2..]));
    try testing.expectError(error.Repeated, parseArgs(&(base_args ++ [_][]const u8{ "--cpus", "4" })));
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

fn contains(argv: []const []const u8, arg: []const u8) bool {
    for (argv) |a| {
        if (std.mem.eql(u8, a, arg)) return true;
    }
    return false;
}

test "qemuArgv for UEFI: Secure Boot firmware, private variables, serial to file" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const c = try parseArgs(&base_args);
    const w = try Work.init(arena.allocator(), c);
    try testing.expectEqualStrings("zig-out/test/stock-uefi.vars.fd", w.vars);
    const argv = try qemuArgv(arena.allocator(), c, w);
    try testing.expectEqualStrings("qemu-system-x86_64", argv[0]);
    try testing.expect(contains(argv, "q35,smm=on"));
    try testing.expect(contains(argv, "driver=cfi.pflash01,property=secure,value=on"));
    try testing.expect(contains(argv, "if=pflash,format=raw,unit=0,readonly=on,file=" ++ ovmf_code));
    try testing.expect(contains(argv, "if=pflash,format=raw,unit=1,file=zig-out/test/stock-uefi.vars.fd"));
    try testing.expect(contains(argv, "file:zig-out/test/stock-uefi.raw"));
    try testing.expect(contains(argv, "media=cdrom,readonly=on,format=raw,file=/srv/images/stock.iso"));
    try testing.expect(contains(argv, "-no-reboot"));
    try testing.expect(contains(argv, "none"));
    for (argv) |a| try testing.expect(std.mem.indexOf(u8, a, "hostfwd") == null);
}

test "qemuArgv for BIOS has no flash; SSH forwards a loopback port only" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const c = try parseArgs(&(withArg("--firmware", "bios") ++ [_][]const u8{
        "--key", "zig-out/test/key", "--port", "10022", "--user", "zethro",
    }));
    const argv = try qemuArgv(arena.allocator(), c, try Work.init(arena.allocator(), c));
    for (argv) |a| try testing.expect(std.mem.indexOf(u8, a, "pflash") == null);
    try testing.expect(contains(argv, "user,id=n0,hostfwd=tcp:127.0.0.1:10022-:22"));
}

test "sshArgv: batch mode, no host key store, fixed command" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const argv = try sshArgv(arena.allocator(), .{ .key = "k", .port = 10022, .user = "zethro" });
    try testing.expectEqualStrings("ssh", argv[0]);
    try testing.expect(contains(argv, "BatchMode=yes"));
    try testing.expect(contains(argv, "UserKnownHostsFile=/dev/null"));
    try testing.expect(contains(argv, "zethro@127.0.0.1"));
    try testing.expectEqualStrings("zethro-doctor", argv[argv.len - 1]);
}

test "statEnded reads the state after the last parenthesis" {
    try testing.expect(!statEnded("4242 (qemu-system-x86) S 1 4242"));
    try testing.expect(statEnded("4242 (qemu-system-x86) Z 1 4242"));
    try testing.expect(!statEnded("4242 (a) Z (b) R 1"));
    try testing.expect(statEnded(""));
}
