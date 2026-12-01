// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The emulator and SSH argument vectors of one matrix cell (09-testing sec. 3), and the
//! files of its run. Every value in a cell passed `matrix.parseArgs`; the vectors are
//! started by argument vector, never through a shell (STANDARD ZT-03, SC-05).

const std = @import("std");

/// Firmware of the Debian `ovmf` package: Secure Boot code with Microsoft's keys enrolled
/// in the variable store, so Debian's signed shim boots as on real machines (09 sec. 2).
pub const ovmf_code = "/usr/share/OVMF/OVMF_CODE_4M.secboot.fd";
pub const ovmf_vars = "/usr/share/OVMF/OVMF_VARS_4M.ms.fd";

pub const Firmware = enum { uefi, bios };

pub const Ssh = struct {
    key: []const u8,
    port: u16,
    user: []const u8,
    /// The guest's static address (09-testing MX-08); null for QEMU's first DHCP address.
    guest: ?[]const u8 = null,
};

/// 09-testing MX-17: the options cell's USB controller, so USBGuard has a bus to guard.
pub const Usb = enum { none, xhci };

/// The image's SHA-256, given or to be read from a sha256sum file (SC-07).
pub const Checksum = union(enum) { hex: [32]u8, sums: []const u8 };

/// One validated matrix cell. Slices borrow from the argument vector.
pub const Cell = struct {
    name: []const u8,
    expect: []const u8,
    image: []const u8,
    sha256: Checksum,
    firmware: Firmware,
    cpus: u8,
    memory_mib: u32,
    disk_gib: u16,
    /// 09-testing MX-16: a screenshot cell's second, empty disk, so the installer asks.
    disks: u8 = 1,
    usb: Usb = .none,
    /// 09-testing MX-20: the first disk is made before the install with other systems on it.
    keep: bool = false,
    /// Seconds the cell may run; null leaves the expectation file's limit.
    timeout_s: ?u32,
    out: []const u8,
    /// The tmpfs directory of the cell's throwaway disk (09-testing MX-03).
    run: []const u8,
    ssh: ?Ssh,
    /// The file of the passphrase an encrypted cell types at `unlock` (09-testing sec. 3).
    passphrase: ?[]const u8 = null,
    /// 09-testing sec. 3: the version `@VERSION@` stands for, from `--version`.
    version: ?[]const u8 = null,
    /// 09-testing MX-15: the file the cell's result goes to; the run then exits 0.
    result: ?[]const u8 = null,
    /// 09-testing MX-09: the repository the guest reaches at 10.0.2.100:80, and the server.
    repo: ?Repo = null,
};

/// Absolute paths without commas or spaces, each one word of QEMU's `guestfwd` option.
pub const Repo = struct { dir: []const u8, serve: []const u8 };

/// What the runner found on the host: KVM it may open.
pub const Host = struct { kvm: bool };

/// Files of one run under `out`, named after the cell.
pub const Work = struct {
    raw: []const u8,
    log: []const u8,
    vars: []const u8,
    /// `<run>/<cell>`, made and removed by the runner; it holds the disk only.
    run_dir: []const u8,
    disk: []const u8,
    /// The second disk of MX-16, used only when the cell has two.
    disk2: []const u8,
    qemu_txt: []const u8,
    /// 09-testing MX-02: the emulator's sockets, one line each.
    sockets: []const u8,
    /// The QMP socket, for screenshots (09-testing sec. 3).
    qmp: []const u8,
    /// `<out>/<cell>-`, the start of a screenshot's name.
    screen_stem: []const u8,

    pub fn init(arena: std.mem.Allocator, cell: Cell) !Work {
        const stem = try std.fmt.allocPrint(arena, "{s}/{s}.", .{ cell.out, cell.name });
        const cat = std.mem.concat;
        const run_dir = try std.fmt.allocPrint(arena, "{s}/{s}", .{ cell.run, cell.name });
        return .{
            .raw = try cat(arena, u8, &.{ stem, "raw" }),
            .log = try cat(arena, u8, &.{ stem, "log" }),
            .vars = try cat(arena, u8, &.{ stem, "vars.fd" }),
            .run_dir = run_dir,
            .disk = try cat(arena, u8, &.{ run_dir, "/disk.qcow2" }),
            .disk2 = try cat(arena, u8, &.{ run_dir, "/disk2.qcow2" }),
            .qemu_txt = try cat(arena, u8, &.{ stem, "qemu.txt" }),
            .sockets = try cat(arena, u8, &.{ stem, "sockets.txt" }),
            .qmp = try cat(arena, u8, &.{ stem, "qmp" }),
            .screen_stem = try std.fmt.allocPrint(arena, "{s}/{s}-", .{ cell.out, cell.name }),
        };
    }

    /// The PNG file of the screenshot `name`.
    pub fn screen(w: Work, arena: std.mem.Allocator, name: []const u8) ![]const u8 {
        return std.mem.concat(arena, u8, &.{ w.screen_stem, name, ".png" });
    }
};

/// The emulator's argument vector; allocated in `arena`. Under KVM the guest gets the host's
/// CPU; without it, TCG and QEMU's own model. The disk boots before the CD, so a cell that
/// installs reboots into the installed system; an empty disk falls through to the CD.
pub fn qemuArgv(arena: std.mem.Allocator, cell: Cell, work: Work, host: Host) ![]const []const u8 {
    const fmt = std.fmt.allocPrint;
    const uefi = cell.firmware == .uefi;
    // 09-testing MX-03: speed settings on the throwaway disk only.
    const drive = "if=none,id=disk{d},format=qcow2,file={s},cache=unsafe,aio=io_uring," ++
        "discard=unmap,detect-zeroes=unmap";
    const disk = try fmt(arena, drive, .{ 0, work.disk });
    const cdrom = try fmt(
        arena,
        "if=none,id=cd0,media=cdrom,readonly=on,format=raw,file={s}",
        .{cell.image},
    );
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.append(arena, "qemu-system-x86_64");
    try appendMachine(arena, &argv, cell, host);
    try argv.appendSlice(arena, &.{
        "-display", "none",
        "-monitor", "none",
        "-qmp",     try fmt(arena, "unix:{s},server=on,wait=off", .{work.qmp}),
        // serial.zig: the console on standard output, a pipe.
        "-serial",  "stdio",
        "-drive",   disk,
        "-device",  "virtio-blk-pci,drive=disk0,bootindex=1",
        "-drive",   cdrom,
        "-device",  "ide-cd,drive=cd0,bus=ide.0,bootindex=2",
    });
    // MX-16: the second disk, never booted.
    if (cell.disks == 2) try argv.appendSlice(arena, &.{
        "-drive",  try fmt(arena, drive, .{ 1, work.disk2 }),
        "-device", "virtio-blk-pci,drive=disk1",
    });
    // MX-17: a USB controller, so USBGuard has a bus to guard.
    if (cell.usb == .xhci) try argv.appendSlice(arena, &.{ "-device", "qemu-xhci,id=usb0" });
    if (uefi) try argv.appendSlice(arena, &.{
        "-global", "driver=cfi.pflash01,property=secure,value=on",
        "-drive",  "if=pflash,format=raw,unit=0,readonly=on,file=" ++ ovmf_code,
        "-drive",  try fmt(arena, "if=pflash,format=raw,unit=1,file={s}", .{work.vars}),
    });
    if (cell.ssh) |ssh| try argv.appendSlice(arena, &.{
        // 03-installer IN-07: the guest reaches the forwarded port and nothing outside.
        "-netdev",
        try netdev(arena, cell, ssh),
        "-device",
        "virtio-net-pci,netdev=n0",
    }) else try argv.appendSlice(arena, &.{ "-nic", "none" });
    return argv.items;
}

/// The user network: SSH from a loopback port; with a repository, 10.0.2.100:80 to the
/// runner's file server, which QEMU starts per connection (09-testing MX-09).
fn netdev(arena: std.mem.Allocator, cell: Cell, ssh: Ssh) ![]const u8 {
    const fmt = std.fmt.allocPrint;
    const net = "user,id=n0,restrict=on,hostfwd=tcp:127.0.0.1:{d}-{s}:22";
    const base = try fmt(arena, net, .{ ssh.port, ssh.guest orelse "" });
    const r = cell.repo orelse return base;
    return fmt(arena, "{s},guestfwd=tcp:10.0.2.100:80-cmd:{s} {s}", .{ base, r.serve, r.dir });
}

/// Machine, accelerator, CPU and memory; guest memory is ordinary memory (no huge pages, by
/// decision of the project owner).
fn appendMachine(
    arena: std.mem.Allocator,
    argv: *std.ArrayList([]const u8),
    cell: Cell,
    host: Host,
) !void {
    const fmt = std.fmt.allocPrint;
    try argv.appendSlice(arena, &.{
        "-machine", if (cell.firmware == .uefi) "q35,smm=on" else "q35",
        "-accel",   if (host.kvm) "kvm" else "tcg",
        "-cpu",     if (host.kvm) "host" else "max",
        "-smp",     try fmt(arena, "{d}", .{cell.cpus}),
        "-m",       try fmt(arena, "{d}", .{cell.memory_mib}),
    });
}

/// The SSH argument vector up to the target; the runner appends the fixed command of the
/// expectation file's check. Allocated in `arena`. Each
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
    try argv.append(arena, target);
    return argv.items;
}

const testing = std.testing;

const test_cell: Cell = .{
    .name = "stock-uefi",
    .expect = "tests/matrix/stock-uefi.expect",
    .image = "/srv/images/stock.iso",
    .sha256 = .{ .sums = "x" },
    .firmware = .uefi,
    .cpus = 2,
    .memory_mib = 2048,
    .disk_gib = 16,
    .timeout_s = null,
    .out = "zig-out/test",
    .run = "/store/zethro/cache/run",
    .ssh = null,
};

const kvm: Host = .{ .kvm = true };

fn contains(argv: []const []const u8, arg: []const u8) bool {
    for (argv) |a| {
        if (std.mem.eql(u8, a, arg)) return true;
    }
    return false;
}

test "qemuArgv for UEFI: Secure Boot firmware, private variables, serial to file" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const c = test_cell;
    const w = try Work.init(arena.allocator(), c);
    try testing.expectEqualStrings("zig-out/test/stock-uefi.vars.fd", w.vars);
    const argv = try qemuArgv(arena.allocator(), c, w, kvm);
    try testing.expectEqualStrings("qemu-system-x86_64", argv[0]);
    try testing.expect(contains(argv, "q35,smm=on"));
    try testing.expect(contains(argv, "driver=cfi.pflash01,property=secure,value=on"));
    try testing.expect(
        contains(argv, "if=pflash,format=raw,unit=0,readonly=on,file=" ++ ovmf_code),
    );
    try testing.expect(
        contains(argv, "if=pflash,format=raw,unit=1,file=zig-out/test/stock-uefi.vars.fd"),
    );
    // The console through a pipe on standard output (serial.zig).
    try testing.expect(contains(argv, "stdio"));
    for (argv) |a| try testing.expect(std.mem.indexOf(u8, a, "file:") == null);
    const cdrom = "if=none,id=cd0,media=cdrom,readonly=on,format=raw,file=/srv/images/stock.iso";
    try testing.expect(contains(argv, cdrom));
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
    var c = test_cell;
    c.firmware = .bios;
    c.ssh = .{ .key = "zig-out/test/key", .port = 10022, .user = "tester" };
    const argv = try qemuArgv(arena.allocator(), c, try Work.init(arena.allocator(), c), kvm);
    for (argv) |a| try testing.expect(std.mem.indexOf(u8, a, "pflash") == null);
    // IN-07: the guest reaches the forwarded port and nothing outside the host.
    try testing.expect(contains(argv, "user,id=n0,restrict=on,hostfwd=tcp:127.0.0.1:10022-:22"));
}

test "qemuArgv: the repository at 10.0.2.100:80, the runner's server per connection (MX-09)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var c = test_cell;
    c.ssh = .{ .key = "k", .port = 10022, .user = "tester" };
    c.repo = .{ .dir = "/w/zig-out/test-repo", .serve = "/w/zig-out/bin/repo-serve" };
    const argv = try qemuArgv(arena.allocator(), c, try Work.init(arena.allocator(), c), kvm);
    const net = "user,id=n0,restrict=on,hostfwd=tcp:127.0.0.1:10022-:22," ++
        "guestfwd=tcp:10.0.2.100:80-cmd:/w/zig-out/bin/repo-serve /w/zig-out/test-repo";
    try testing.expect(contains(argv, net));
}

test "qemuArgv: a static cell's SSH goes to its own address (09-testing MX-08)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var c = test_cell;
    c.ssh = .{ .key = "k", .port = 10023, .user = "tester", .guest = "10.0.2.20" };
    const argv = try qemuArgv(arena.allocator(), c, try Work.init(arena.allocator(), c), kvm);
    const fwd = "user,id=n0,restrict=on,hostfwd=tcp:127.0.0.1:10023-10.0.2.20:22";
    try testing.expect(contains(argv, fwd));
}

test "qemuArgv: a QMP socket beside the cell's files, for screenshots (09-testing sec. 3)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const c = test_cell;
    const w = try Work.init(arena.allocator(), c);
    try testing.expectEqualStrings("zig-out/test/stock-uefi.qmp", w.qmp);
    const argv = try qemuArgv(arena.allocator(), c, w, kvm);
    try testing.expect(contains(argv, "-qmp"));
    try testing.expect(contains(argv, "unix:zig-out/test/stock-uefi.qmp,server=on,wait=off"));
    const png = try w.screen(arena.allocator(), "login");
    try testing.expectEqualStrings("zig-out/test/stock-uefi-login.png", png);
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

test "qemuArgv: the disk on the run directory, opened for speed; it is thrown away" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const c = test_cell;
    const w = try Work.init(arena.allocator(), c);
    try testing.expectEqualStrings("/store/zethro/cache/run/stock-uefi", w.run_dir);
    try testing.expectEqualStrings("/store/zethro/cache/run/stock-uefi/disk.qcow2", w.disk);
    const argv = try qemuArgv(arena.allocator(), c, w, kvm);
    try testing.expect(contains(argv, "if=none,id=disk0,format=qcow2," ++
        "file=/store/zethro/cache/run/stock-uefi/disk.qcow2," ++
        "cache=unsafe,aio=io_uring,discard=unmap,detect-zeroes=unmap"));
    try testing.expect(contains(argv, "virtio-blk-pci,drive=disk0,bootindex=1"));
    // The image is read only and opened as before.
    const cdrom = "if=none,id=cd0,media=cdrom,readonly=on,format=raw,file=/srv/images/stock.iso";
    try testing.expect(contains(argv, cdrom));
}

test "qemuArgv: a second empty disk for a screenshot cell, beside the first, never booted (MX-16)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const w1 = try Work.init(arena.allocator(), test_cell);
    const one = try qemuArgv(arena.allocator(), test_cell, w1, kvm);
    try testing.expect(!contains(one, "virtio-blk-pci,drive=disk1"));
    var c = test_cell;
    c.disks = 2;
    const w = try Work.init(arena.allocator(), c);
    try testing.expectEqualStrings("/store/zethro/cache/run/stock-uefi/disk2.qcow2", w.disk2);
    const argv = try qemuArgv(arena.allocator(), c, w, kvm);
    try testing.expect(contains(argv, "if=none,id=disk1,format=qcow2," ++
        "file=/store/zethro/cache/run/stock-uefi/disk2.qcow2," ++
        "cache=unsafe,aio=io_uring,discard=unmap,detect-zeroes=unmap"));
    try testing.expect(contains(argv, "virtio-blk-pci,drive=disk1"));
    try testing.expect(contains(argv, "virtio-blk-pci,drive=disk0,bootindex=1"));
}

test "qemuArgv: a USB controller for the options cell alone, so USBGuard has a bus (MX-17)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const w = try Work.init(arena.allocator(), test_cell);
    const none = try qemuArgv(arena.allocator(), test_cell, w, kvm);
    for (none) |a| try testing.expect(std.mem.indexOf(u8, a, "xhci") == null);
    var c = test_cell;
    c.usb = .xhci;
    const argv = try qemuArgv(arena.allocator(), c, w, kvm);
    try testing.expect(contains(argv, "qemu-xhci,id=usb0"));
}

test "qemuArgv: the host's CPU under KVM; the emulator's model and TCG without it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const c = test_cell;
    const w = try Work.init(arena.allocator(), c);
    const with = try qemuArgv(arena.allocator(), c, w, kvm);
    try testing.expect(contains(with, "host"));
    try testing.expect(contains(with, "kvm"));
    try testing.expect(!contains(with, "tcg"));
    try testing.expect(!contains(with, "max"));
    const without = try qemuArgv(arena.allocator(), c, w, .{ .kvm = false });
    try testing.expect(contains(without, "max"));
    try testing.expect(contains(without, "tcg"));
    try testing.expect(!contains(without, "kvm"));
    try testing.expect(!contains(without, "host"));
}

test "qemuArgv: ordinary guest memory, no huge pages (decision of the project owner)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const c = test_cell;
    const argv = try qemuArgv(arena.allocator(), c, try Work.init(arena.allocator(), c), kvm);
    for (argv) |a| try testing.expect(std.mem.indexOf(u8, a, "memory-backend") == null);
    try testing.expect(contains(argv, "q35,smm=on"));
}
