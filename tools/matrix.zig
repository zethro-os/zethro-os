// SPDX-License-Identifier: BSD-2-Clause
//! QEMU matrix runner (09-testing sec. 2 and 3): one run is one cell, one emulator, one
//! expectation file, one verdict. This file validates the cell and builds the argument
//! vectors; `runner.zig` runs them.
//!
//! The emulator, `qemu-img` and `ssh` are started by argument vector, never through a shell
//! (HACKING ZT-03, SC-05). Every option is checked by allow-list before use (ZT-04); paths
//! are limited to `[A-Za-z0-9/._+-]`, so no comma reaches QEMU's option parser. The image is
//! verified against its SHA-256 before it is booted (SC-07). The runner writes only under
//! its output directory (SC-11).
//!
//! Exit status: 0 passed, 1 failed, 2 could not run (kernel 04-build-test sec. 7.3); a cell
//! that could not run is never reported as passed.

const std = @import("std");
const runner = @import("runner.zig");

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

const Opt = enum {
    cell,
    expect,
    image,
    sha256,
    firmware,
    cpus,
    memory,
    disk,
    out,
    key,
    port,
    user,
};

const usage =
    \\usage: matrix --cell NAME --expect FILE --image ISO --sha256 HEX --firmware uefi|bios
    \\              --cpus N --memory MIB --disk GIB --out DIR [--key FILE --port N --user NAME]
    \\
;

/// Parses and validates `--name value` pairs; `args` excludes the program name. Required:
/// cell, expect, image, sha256, firmware, cpus, memory (MiB), disk (GiB), out. Optional as
/// a group: key, port, user for the SSH phase.
pub fn parseArgs(args: []const []const u8) ArgError!Cell {
    var raw: std.EnumArray(Opt, ?[]const u8) = .initFill(null);
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const flag = args[i];
        if (!std.mem.startsWith(u8, flag, "--")) return error.UnknownOption;
        const opt = std.meta.stringToEnum(Opt, flag[2..]) orelse return error.UnknownOption;
        if (i + 1 >= args.len) return error.MissingValue;
        if (raw.get(opt) != null) return error.Repeated;
        raw.set(opt, args[i + 1]);
    }
    var ssh_given: u8 = 0;
    for ([_]Opt{ .key, .port, .user }) |o| ssh_given += @intFromBool(raw.get(o) != null);
    if (ssh_given != 0 and ssh_given != 3) return error.MissingOption;
    return .{
        .name = try checkName(try need(&raw, .cell)),
        .expect = try checkPath(try need(&raw, .expect)),
        .image = try checkPath(try need(&raw, .image)),
        .sha256 = try checkSha256(try need(&raw, .sha256)),
        .firmware = std.meta.stringToEnum(Firmware, try need(&raw, .firmware)) orelse
            return error.BadValue,
        .cpus = try checkInt(u8, try need(&raw, .cpus), 1, 64),
        .memory_mib = try checkInt(u32, try need(&raw, .memory), 256, 65536),
        .disk_gib = try checkInt(u16, try need(&raw, .disk), 1, 1024),
        .out = try checkPath(try need(&raw, .out)),
        .ssh = if (ssh_given == 0) null else .{
            .key = try checkPath(raw.get(.key).?),
            .port = try checkInt(u16, raw.get(.port).?, 1024, 65535),
            .user = try checkUser(raw.get(.user).?),
        },
    };
}

fn need(raw: *const std.EnumArray(Opt, ?[]const u8), opt: Opt) ArgError![]const u8 {
    return raw.get(opt) orelse error.MissingOption;
}

fn checkName(s: []const u8) ArgError![]const u8 {
    if (s.len == 0 or s.len > 64) return error.BadValue;
    for (s) |c| {
        if (!std.ascii.isDigit(c) and !std.ascii.isLower(c) and c != '-') return error.BadValue;
    }
    return s;
}

fn checkPath(s: []const u8) ArgError![]const u8 {
    if (s.len == 0 or s.len > 4096 or s[0] == '-') return error.BadValue;
    for (s) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "/._+-", c) == null)
        return error.BadValue;
    return s;
}

fn checkSha256(s: []const u8) ArgError![32]u8 {
    var out: [32]u8 = undefined;
    if (s.len != 64) return error.BadValue;
    for (s) |c| if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return error.BadValue;
    _ = std.fmt.hexToBytes(&out, s) catch return error.BadValue;
    return out;
}

fn checkInt(comptime T: type, s: []const u8, min: T, max: T) ArgError!T {
    const n = std.fmt.parseInt(T, s, 10) catch return error.BadValue;
    return if (n < min or n > max) error.BadValue else n;
}

fn checkUser(s: []const u8) ArgError![]const u8 {
    if (s.len == 0 or s.len > 32) return error.BadValue;
    if (!std.ascii.isLower(s[0]) and s[0] != '_') return error.BadValue;
    for (s) |c| if (!std.ascii.isDigit(c) and !std.ascii.isLower(c) and c != '_' and c != '-')
        return error.BadValue;
    return s;
}

/// Files of one run under `out`, named after the cell.
pub const Work = struct {
    raw: []const u8,
    log: []const u8,
    vars: []const u8,
    disk: []const u8,
    qemu_txt: []const u8,

    pub fn init(arena: std.mem.Allocator, cell: Cell) !Work {
        const stem = try std.fmt.allocPrint(arena, "{s}/{s}.", .{ cell.out, cell.name });
        const cat = std.mem.concat;
        return .{
            .raw = try cat(arena, u8, &.{ stem, "raw" }),
            .log = try cat(arena, u8, &.{ stem, "log" }),
            .vars = try cat(arena, u8, &.{ stem, "vars.fd" }),
            .disk = try cat(arena, u8, &.{ stem, "qcow2" }),
            .qemu_txt = try cat(arena, u8, &.{ stem, "qemu.txt" }),
        };
    }
};

/// The emulator's argument vector; allocated in `arena`. KVM is tried first and QEMU falls
/// back to TCG when `/dev/kvm` cannot be opened.
pub fn qemuArgv(arena: std.mem.Allocator, cell: Cell, work: Work) ![]const []const u8 {
    const fmt = std.fmt.allocPrint;
    const uefi = cell.firmware == .uefi;
    const cpus = try fmt(arena, "{d}", .{cell.cpus});
    const memory = try fmt(arena, "{d}", .{cell.memory_mib});
    const serial = try fmt(arena, "file:{s}", .{work.raw});
    const disk = try fmt(arena, "if=virtio,format=qcow2,file={s}", .{work.disk});
    const cdrom = try fmt(arena, "media=cdrom,readonly=on,format=raw,file={s}", .{cell.image});
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(arena, &.{
        "qemu-system-x86_64", "-no-reboot",
        "-machine",           if (uefi) "q35,smm=on" else "q35",
        "-accel",             "kvm",
        "-accel",             "tcg",
        "-cpu",               "max",
        "-smp",               cpus,
        "-m",                 memory,
        "-display",           "none",
        "-monitor",           "none",
        "-serial",            serial,
        "-drive",             disk,
        "-drive",             cdrom,
    });
    if (uefi) try argv.appendSlice(arena, &.{
        "-global", "driver=cfi.pflash01,property=secure,value=on",
        "-drive",  "if=pflash,format=raw,unit=0,readonly=on,file=" ++ ovmf_code,
        "-drive",  try fmt(arena, "if=pflash,format=raw,unit=1,file={s}", .{work.vars}),
    });
    if (cell.ssh) |ssh| try argv.appendSlice(arena, &.{
        "-netdev", try fmt(arena, "user,id=n0,hostfwd=tcp:127.0.0.1:{d}-:22", .{ssh.port}),
        "-device", "virtio-net-pci,netdev=n0",
    }) else try argv.appendSlice(arena, &.{ "-nic", "none" });
    return argv.items;
}

/// The argument vector that runs `zethro-doctor` in the guest; allocated in `arena`. Each
/// run boots a fresh guest with a fresh host key on a loopback port, so no host key is
/// stored or checked; the guest is reachable from this machine only.
pub fn sshArgv(arena: std.mem.Allocator, ssh: Ssh) ![]const []const u8 {
    const port = try std.fmt.allocPrint(arena, "{d}", .{ssh.port});
    const target = try std.fmt.allocPrint(arena, "{s}@127.0.0.1", .{ssh.user});
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.append(arena, "ssh");
    try argv.appendSlice(arena, &.{
        "-F", "/dev/null",
        "-o", "BatchMode=yes",
        "-o", "StrictHostKeyChecking=no",
        "-o", "UserKnownHostsFile=/dev/null",
        "-o", "ConnectTimeout=10",
        "-o", "LogLevel=ERROR",
        "-i", ssh.key,
        "-p", port,
    });
    try argv.appendSlice(arena, &.{ target, "zethro-doctor" });
    return argv.items;
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const args = try init.minimal.args.toSlice(arena);
    const cell = parseArgs(args[1..]) catch |err| {
        try w.print("could not run: {t}\n{s}", .{ err, usage });
        try w.flush();
        return 2;
    };
    const work = try Work.init(arena, cell);
    const status = try runner.run(init.gpa, arena, init.io, w, .{
        .name = cell.name,
        .expect = cell.expect,
        .image = cell.image,
        .sha256 = cell.sha256,
        .out = cell.out,
        .qemu = try qemuArgv(arena, cell, work),
        .ssh = if (cell.ssh) |s| try sshArgv(arena, s) else null,
        .vars = if (cell.firmware == .uefi) .{ .from = ovmf_vars, .to = work.vars } else null,
        .disk = work.disk,
        .disk_gib = cell.disk_gib,
        .raw = work.raw,
        .log = work.log,
        .qemu_txt = work.qemu_txt,
    });
    try w.flush();
    return status;
}

test {
    _ = runner;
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
    try testing.expect(
        contains(argv, "if=pflash,format=raw,unit=0,readonly=on,file=" ++ ovmf_code),
    );
    try testing.expect(
        contains(argv, "if=pflash,format=raw,unit=1,file=zig-out/test/stock-uefi.vars.fd"),
    );
    try testing.expect(contains(argv, "file:zig-out/test/stock-uefi.raw"));
    const cdrom = "if=none,id=cd0,media=cdrom,readonly=on,format=raw,file=/srv/images/stock.iso";
    try testing.expect(contains(argv, cdrom));
    try testing.expect(contains(argv, "if=none,id=disk0,format=qcow2,file=zig-out/test/stock-uefi.qcow2"));
    // The installer reboots into the installed system: the disk boots first once it can.
    try testing.expect(contains(argv, "virtio-blk-pci,drive=disk0,bootindex=1"));
    try testing.expect(contains(argv, "ide-cd,drive=cd0,bus=ide.0,bootindex=2"));
    try testing.expect(!contains(argv, "-no-reboot"));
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

test "sshArgv: batch mode, no host key store, target last" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const argv = try sshArgv(arena.allocator(), .{ .key = "k", .port = 10022, .user = "zethro" });
    try testing.expectEqualStrings("ssh", argv[0]);
    try testing.expect(contains(argv, "BatchMode=yes"));
    try testing.expect(contains(argv, "UserKnownHostsFile=/dev/null"));
    try testing.expect(contains(argv, "zethro@127.0.0.1"));
    try testing.expectEqualStrings("zethro@127.0.0.1", argv[argv.len - 1]);
}

test "parseArgs takes a sums file in place of the checksum, never both" {
    var a = base_args;
    a[6] = "--sums";
    a[7] = "zig-out/test/image.iso.sha256";
    const c = try parseArgs(&a);
    try testing.expectEqualStrings("zig-out/test/image.iso.sha256", c.sha256.sums);
    try testing.expectError(error.BadValue, parseArgs(&(base_args ++ [_][]const u8{ "--sums", "x.sha256" })));
    try testing.expectError(error.MissingOption, parseArgs(&(base_args[0..6].* ++ base_args[8..].*)));
}

test "sumsLookup finds the image's line of a sha256sum file" {
    const sums =
        \\c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92  zethro-os-0.1-server-amd64-test.iso
        \\0000000000000000000000000000000000000000000000000000000000000000  other.iso
        \\
    ;
    const hex = sumsLookup(sums, "/srv/cache/zethro-os-0.1-server-amd64-test.iso").?;
    try testing.expectEqualStrings("c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92", hex);
    try testing.expect(sumsLookup(sums, "missing.iso") == null);
    try testing.expect(sumsLookup("c998  zethro.iso\n", "zethro.iso") == null);
}
