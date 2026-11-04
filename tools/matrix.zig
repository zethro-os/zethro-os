// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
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
const cmd = @import("matrix_cmd.zig");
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
    disks,
    usb,
    keep,
    out,
    run,
    timeout,
    key,
    port,
    user,
    passphrase,
    guest,
    repo,
    serve,
    result,
    version,
};

const usage =
    \\usage: matrix --cell NAME --expect FILE --image ISO (--sha256 HEX | --sums FILE)
    \\              --firmware uefi|bios
    \\              --cpus N --memory MIB --disk GIB [--disks 1|2] --out DIR --run TMPFS-DIR
    \\              [--usb none|xhci] [--keep yes] [--timeout SECONDS]
    \\              [--key FILE --port N --user NAME [--guest 10.0.2.N]
    \\               [--repo DIR --serve BIN]] [--passphrase FILE] [--result FILE]
    \\              [--version X.Y.Z]
    \\       matrix --list
    \\       matrix report --dir DIR --root DIR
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
    const repo_given = @as(u8, @intFromBool(raw.get(.repo) != null)) +
        @intFromBool(raw.get(.serve) != null);
    if (repo_given == 1 or (repo_given == 2 and ssh_given == 0)) return error.MissingOption;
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
        .disks = if (raw.get(.disks)) |n| try args.int(u8, n, 1, 2) else 1,
        .usb = if (raw.get(.usb)) |u| try args.oneOf(qemu.Usb, u) else .none,
        .keep = if (raw.get(.keep)) |_| true else false,
        .out = try args.path(try args.need(raw.get(.out))),
        .run = try absolute(try args.path(try args.need(raw.get(.run)))),
        .timeout_s = if (raw.get(.timeout)) |t| try args.int(u32, t, 1, 3600) else null,
        .passphrase = if (raw.get(.passphrase)) |p| try args.path(p) else null,
        .result = if (raw.get(.result)) |p| try args.path(p) else null,
        .version = raw.get(.version),
        // 09-testing MX-09: one word each of QEMU's guestfwd.
        .repo = if (repo_given == 0) null else .{
            .dir = try absolute(try args.path(raw.get(.repo).?)),
            .serve = try absolute(try args.path(raw.get(.serve).?)),
        },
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
    // 09-testing MX-01, MX-15: the cells, and the nightly report.
    if (argv.len == 2 and std.mem.eql(u8, argv[1], "--list")) {
        try cmd.list(w);
        try w.flush();
        return 0;
    }
    if (argv.len > 1 and std.mem.eql(u8, argv[1], "report")) {
        const code = try cmd.reportCommand(init.io, arena, w, argv[2..]);
        try w.flush();
        return code;
    }
    const cell = parseArgs(argv[1..]) catch |err| {
        try w.print("could not run: {t}\n{s}", .{ err, usage });
        try w.flush();
        return 2;
    };
    // MX-15: with --result, every outcome is kept, and the run goes on whatever the cell did.
    var captured: std.Io.Writer.Allocating = .init(arena);
    const out = if (cell.result != null) &captured.writer else w;
    const status = try runCell(init, arena, out, cell);
    if (cell.result) |file| {
        try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = file, .data = captured.written() });
        try w.writeAll(captured.written());
        try w.print("matrix: result {s}\n", .{file});
        try w.flush();
        return 0;
    }
    try w.flush();
    return status;
}

/// One cell: its image's digest and passphrase read, then the runner.
fn runCell(init: std.process.Init, arena: std.mem.Allocator, w: *std.Io.Writer, cell: Cell) !u8 {
    const io, const gpa = .{ init.io, init.gpa };
    const sha256 = readSha256(io, arena, cell) catch |err| {
        try w.print("could not run {s}: the image's SHA-256: {t}\n", .{ cell.name, err });
        return 2;
    };
    const passphrase = readPassphrase(io, arena, cell) catch |err| {
        try w.print("could not run {s}: {s}: {t}\n", .{ cell.name, cell.passphrase.?, err });
        return 2;
    };
    const work = try qemu.Work.init(arena, cell);
    const machine = host.probe(io);
    return runner.run(gpa, arena, io, w, .{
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
        .disk2 = if (cell.disks == 2) work.disk2 else null,
        .disk_gib = cell.disk_gib,
        .keep = cell.keep,
        .timeout_s = cell.timeout_s,
        .raw = work.raw,
        .log = work.log,
        .qemu_txt = work.qemu_txt,
        .sockets = work.sockets,
        .qmp = work.qmp,
        .screen_stem = work.screen_stem,
        .passphrase = passphrase,
        .version = cell.version,
    });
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
    _ = @import("matrix_test.zig");
    _ = @import("sockets.zig");
    _ = @import("cells.zig");
    _ = @import("report.zig");
    _ = @import("sink.zig");
    _ = @import("phases.zig");
    _ = @import("expect.zig");
    _ = cmd;
}
