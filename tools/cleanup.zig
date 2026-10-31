// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! QEMU never outlives the runner (09-testing sec. 3): the emulator starts under
//! `setpriv --pdeathsig KILL` in its own process group, and while a cell runs, SIGINT,
//! SIGTERM and SIGHUP kill that group and remove the cell's disk and directory on the run
//! tmpfs before the runner ends by the same signal.
//!
//! Invariants: the signal handler calls only `kill`, `unlink` and `rmdir` on values stored
//! before it was installed (async-signal-safe); one cell per process, so one guard.

const std = @import("std");
const linux = std.os.linux;

/// The argument vector before the emulator's: `prctl(PR_SET_PDEATHSIG, SIGKILL)`, then exec,
/// so QEMU keeps the runner's child's process ID and dies when the runner does.
pub const pdeathsig = [_][]const u8{ "setpriv", "--pdeathsig", "KILL", "--" };

/// What a signal or the end of a run cleans up: the emulator's process group, the disk and
/// the cell's directory. Paths are copied into the guard, NUL-terminated.
pub const Guard = struct {
    pgid: linux.pid_t,
    disk: [max_path:0]u8,
    dir: [max_path:0]u8,
};

pub const max_path = 4096;

/// Stores `pgid`, `disk` and `dir` and installs the handlers. Paths longer than
/// `max_path` are refused.
pub fn arm(pgid: linux.pid_t, disk: []const u8, dir: []const u8) error{NameTooLong}!void {
    if (disk.len > max_path or dir.len > max_path) return error.NameTooLong;
    guard.pgid = pgid;
    @memcpy(guard.disk[0..disk.len], disk);
    guard.disk[disk.len] = 0;
    @memcpy(guard.dir[0..dir.len], dir);
    guard.dir[dir.len] = 0;
    armed.store(true, .release);
    const act: linux.Sigaction = .{
        .handler = .{ .handler = onSignal },
        .mask = linux.sigemptyset(),
        // Back to the default on entry, so the re-raised signal ends the process.
        .flags = linux.SA.RESETHAND,
    };
    for (signals) |sig| _ = linux.sigaction(sig, &act, null);
}

/// Kills the group and removes the disk and the directory now; the handlers stay off after.
pub fn disarm() void {
    const dfl: linux.Sigaction = .{
        .handler = .{ .handler = linux.SIG.DFL },
        .mask = linux.sigemptyset(),
        .flags = 0,
    };
    for (signals) |sig| _ = linux.sigaction(sig, &dfl, null);
    clean();
}

const signals = [_]linux.SIG{ .INT, .TERM, .HUP };

var guard: Guard = .{ .pgid = 0, .disk = undefined, .dir = undefined };
var armed: std.atomic.Value(bool) = .init(false);

/// Once per arming, from the handler or from `disarm`, whichever comes first.
fn clean() void {
    if (!armed.swap(false, .acq_rel)) return;
    if (guard.pgid > 0) _ = linux.kill(-guard.pgid, .KILL);
    _ = linux.unlink(&guard.disk);
    _ = linux.rmdir(&guard.dir);
}

fn onSignal(sig: linux.SIG) callconv(.c) void {
    clean();
    finish(sig);
}

/// How a handled signal ends the process; tests replace it.
pub var finish: *const fn (linux.SIG) void = reraise;

fn reraise(sig: linux.SIG) void {
    _ = linux.kill(linux.getpid(), sig);
}

const testing = std.testing;

var seen: std.atomic.Value(u32) = .init(0);

fn record(sig: linux.SIG) void {
    seen.store(@backingInt(sig), .release);
}

fn tempDir(buf: []u8) ![]const u8 {
    return std.fmt.bufPrint(buf, "/tmp/zethro-cleanup-test-{d}", .{linux.getpid()});
}

/// A `sleep` in its own process group, as the runner starts QEMU.
fn sleeper(io: std.Io) !std.process.Child {
    return std.process.spawn(io, .{
        .argv = &.{ "sleep", "60" },
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
        .pgid = 0,
    });
}

fn gone(path: []const u8) bool {
    std.Io.Dir.cwd().access(testing.io, path, .{}) catch return true;
    return false;
}

test "a SIGTERM kills the emulator's group and removes the disk and the cell's directory" {
    const io = testing.io;
    var dir_buf: [128]u8 = undefined;
    const dir = try tempDir(&dir_buf);
    var disk_buf: [160]u8 = undefined;
    const disk = try std.fmt.bufPrint(&disk_buf, "{s}/disk.qcow2", .{dir});
    try std.Io.Dir.cwd().createDirPath(io, dir);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = disk, .data = "qcow2" });
    var child = try sleeper(io);
    const pid = child.id.?;

    finish = record;
    defer finish = reraise;
    seen.store(0, .release);
    try arm(pid, disk, dir);
    _ = linux.kill(linux.getpid(), .TERM);
    // The signal may land on another thread of the test runner: wait for the handler.
    var waited: usize = 0;
    while (seen.load(.acquire) == 0 and waited < 200) : (waited += 1)
        try io.sleep(.fromMilliseconds(10), .awake);
    try testing.expectEqual(@backingInt(linux.SIG.TERM), seen.load(.acquire));
    const term = try child.wait(io);
    try testing.expectEqual(std.process.Child.Term{ .signal = .KILL }, term);
    try testing.expect(gone(disk));
    try testing.expect(gone(dir));
}

test "disarm, the ordinary way out, cleans up the same and leaves the handlers off" {
    const io = testing.io;
    var dir_buf: [128]u8 = undefined;
    const dir = try tempDir(&dir_buf);
    var disk_buf: [160]u8 = undefined;
    const disk = try std.fmt.bufPrint(&disk_buf, "{s}/disk.qcow2", .{dir});
    try std.Io.Dir.cwd().createDirPath(io, dir);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = disk, .data = "qcow2" });
    var child = try sleeper(io);
    try arm(child.id.?, disk, dir);
    disarm();
    try testing.expectEqual(std.process.Child.Term{ .signal = .KILL }, try child.wait(io));
    try testing.expect(gone(dir));
    var old: linux.Sigaction = undefined;
    _ = linux.sigaction(.TERM, null, &old);
    try testing.expect(old.handler.handler == linux.SIG.DFL);
}

test "a path too long for the guard is refused" {
    const long: [max_path + 1]u8 = @splat('a');
    try testing.expectError(error.NameTooLong, arm(1, &long, "/tmp"));
}

fn startWrapped(out: *?std.process.Child) void {
    out.* = std.process.spawn(testing.io, .{
        .argv = &(pdeathsig ++ [_][]const u8{ "sleep", "60" }),
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
    }) catch null;
    // The signal is set by setpriv before its exec: a parent that ends sooner leaves the
    // child without it. Wait until the child runs `sleep`.
    const pid = (out.* orelse return).id.?;
    var path_buf: [32]u8 = undefined;
    const path = std.fmt.bufPrint(&path_buf, "/proc/{d}/comm", .{pid}) catch return;
    for (0..500) |_| {
        var comm_buf: [32]u8 = undefined;
        const comm = std.Io.Dir.cwd().readFile(testing.io, path, &comm_buf) catch return;
        if (std.mem.eql(u8, comm, "sleep\n")) return;
        testing.io.sleep(.fromMilliseconds(10), .awake) catch return;
    }
}

test "the emulator dies with the thread that started it (setpriv --pdeathsig KILL)" {
    // The parent-death signal follows the thread that forked: when it ends, so does the child.
    var child: ?std.process.Child = null;
    const t = try std.Thread.spawn(.{}, startWrapped, .{&child});
    t.join();
    try testing.expect(child != null);
    const term = try child.?.wait(testing.io);
    try testing.expectEqual(std.process.Child.Term{ .signal = .KILL }, term);
}
