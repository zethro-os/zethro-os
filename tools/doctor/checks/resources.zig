// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Doctor checks of resource use (R-BASE-03; 04-desktop sec. 4; 09-testing sec. 5): memory in
//! use, `MemTotal` less `MemAvailable` (as `free` reports it) less the doctor's own resident
//! memory, at least 60 seconds after boot, and the disk the installed file systems use, against
//! the edition's limits, less a test image's pool, which the product image does not carry;
//! on the desktop the memory is measured only while a graphical session
//! runs (idle after login), and then no process may use more than 2 percent of a CPU over the
//! sampling window. Without a session the desktop's idle figures are reported as skipped.
//! Under `zethro-update`, its parent, the idle figures are not measured: apt has just run.
//! The memory is judged only on a machine no larger than the edition's smallest matrix cell,
//! as R-BASE-03 states; on a larger one its figure is reported as skipped (09-testing sec. 5).

const std = @import("std");
const builtin = @import("builtin");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;

const id = "R-BASE-03";

/// `cell_mib`: the memory of the edition's smallest matrix cell, the most `MemTotal` at which
/// the memory limit is judged.
/// `hardware_mib`: the figure on a larger machine, measured on hardware (D10.12), if any.
pub const Limits = struct {
    memory_mib: u64,
    disk_mib: u64,
    cell_mib: u64,
    hardware_mib: ?u64 = null,
};

/// R-BASE-03: server under 2560 MiB of disk and 384 MiB of memory on its 2 GiB cell, desktop
/// 6 GiB and 800 MiB on its 8 GiB cell.
pub fn limits(edition: step.Edition) Limits {
    return switch (edition) {
        .server => .{ .memory_mib = 384, .disk_mib = 2560, .cell_mib = 2048 },
        .desktop => .{
            .memory_mib = 800,
            .disk_mib = 6144,
            .cell_mib = 8192,
            .hardware_mib = 1300,
        },
    };
}

/// R-BASE-03: memory is measured at least this long after boot.
pub const settle_s = 60;

/// Seconds still to wait before `settle_s` after boot, from `/proc/uptime`; the full wait
/// when the text does not parse.
pub fn settle(uptime: []const u8) u64 {
    const first = std.mem.sliceTo(std.mem.trim(u8, uptime, " \n"), ' ');
    const whole = std.mem.sliceTo(first, '.');
    const up = std.fmt.parseUnsigned(u64, whole, 10) catch return settle_s;
    return settle_s -| up;
}

/// 04-desktop sec. 4: no process above 2 percent CPU at idle.
pub const cpu_percent = 2;
/// The sampling window; no wait in the unit tests, whose process table does not move.
const window_s: u64 = if (builtin.is_test) 0 else 10;
/// USER_HZ of Linux on x86-64: the unit of `utime` and `stime` in `/proc/<pid>/stat`.
const ticks_per_s = 100;
/// File systems that hold the installation (`df --local` also lists tmpfs and the like).
const installed_fs = [_][]const u8{ "ext4", "ext3", "ext2", "vfat", "xfs", "btrfs" };

pub fn resources(c: *step.Ctx, r: *Report) !void {
    const lim = limits(c.edition);
    try disk(c, r, lim);
    // 08-pipeline ZU-05: right after apt the system is not idle.
    if (try underUpdate(c) or try updateThisBoot(c))
        return r.add(.skip, id, "idle use not measured: after an update", .{});
    if (c.edition == .desktop and !try graphicalSession(c))
        return r.add(.skip, id, "idle use not measured: no graphical session", .{});
    const wait = settle(try readProc(c, "proc/uptime") orelse "");
    if (!builtin.is_test) try c.io.sleep(.fromSeconds(@intCast(wait)), .awake);
    try memory(c, r, lim);
    if (c.edition == .desktop) try cpu(c, r);
}

fn memory(c: *step.Ctx, r: *Report, lim: Limits) !void {
    const info = try readProc(c, "proc/meminfo") orelse
        return r.add(.fail, id, "no /proc/meminfo", .{});
    const total = field(info, "MemTotal:") orelse return r.add(.fail, id, "no MemTotal", .{});
    const avail = field(info, "MemAvailable:") orelse
        return r.add(.fail, id, "no MemAvailable", .{});
    // R-BASE-03: the doctor's own process is not the system's idle use.
    const status = try readProc(c, "proc/self/status") orelse "";
    const own = field(status, "RssAnon:") orelse 0;
    const used = (total -| avail -| own) / 1024;
    // D10.12 item 7: on a larger machine the desktop is judged against its hardware figure.
    if (total / 1024 > lim.cell_mib) if (lim.hardware_mib) |hw| {
        const text = "memory in use {d} MiB, {s} {d} MiB (hardware)";
        if (used > hw) return r.add(.fail, id, text, .{ used, "over", hw });
        return r.add(.ok, id, text, .{ used, "within", hw });
    };
    if (total / 1024 > lim.cell_mib) return r.add(
        .skip,
        id,
        "memory in use {d} MiB, not judged: the limit of {d} MiB holds up to {d} MiB",
        .{ used, lim.memory_mib, lim.cell_mib },
    );
    if (used > lim.memory_mib)
        return r.add(.fail, id, "memory in use {d} MiB, over {d} MiB", .{ used, lim.memory_mib });
    try r.add(.ok, id, "memory in use {d} MiB, within {d} MiB", .{ used, lim.memory_mib });
}

/// The value in kB of a `/proc/meminfo` line, or null.
fn field(info: []const u8, name: []const u8) ?u64 {
    var lines = std.mem.splitScalar(u8, info, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, name)) continue;
        var f = std.mem.tokenizeAny(u8, line[name.len..], " \t");
        return std.fmt.parseUnsigned(u64, f.next() orelse return null, 10) catch null;
    }
    return null;
}

fn disk(c: *step.Ctx, r: *Report, lim: Limits) !void {
    const out = try c.must(&.{ "df", "--local", "-B1", "--output=fstype,used" });
    var bytes: u64 = 0;
    var lines = std.mem.splitScalar(u8, out.stdout, '\n');
    _ = lines.next(); // the heading
    while (lines.next()) |line| {
        var f = std.mem.tokenizeScalar(u8, line, ' ');
        const fstype = f.next() orelse continue;
        const used = std.fmt.parseUnsigned(u64, f.next() orelse continue, 10) catch continue;
        for (installed_fs) |want| {
            if (std.mem.eql(u8, fstype, want)) bytes += used;
        }
    }
    // R-BASE-03: the pool of a test image (IN-07) is a test artefact, not the installation.
    const pool = try poolBytes(c);
    // 03-installer IN-18: the swap of the encrypted custom layout is a file on the root; like
    // the swap volume of the default entries it is not the installation's size.
    const swap = swapFileBytes(try readProc(c, "proc/swaps") orelse "");
    const mib = (bytes -| pool -| swap) >> 20;
    const pool_note = if (pool == 0) "" else try std.fmt.allocPrint(
        c.arena,
        ", without the test pool of {d} MiB",
        .{pool >> 20},
    );
    const note = if (swap == 0) pool_note else try std.fmt.allocPrint(
        c.arena,
        "{s}, without the swap file of {d} MiB",
        .{ pool_note, swap >> 20 },
    );
    if (mib > lim.disk_mib)
        return r.add(.fail, id, "disk in use {d} MiB, over {d} MiB{s}", .{
            mib, lim.disk_mib, note,
        });
    try r.add(.ok, id, "disk in use {d} MiB, within {d} MiB{s}", .{ mib, lim.disk_mib, note });
}

/// The bytes of the swap files of a `/proc/swaps` listing: the lines of type `file`, whose size
/// is in KiB.
fn swapFileBytes(text: []const u8) u64 {
    var total: u64 = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    _ = lines.next(); // the heading
    while (lines.next()) |line| {
        var f = std.mem.tokenizeAny(u8, line, " \t");
        _ = f.next() orelse continue;
        if (!std.mem.eql(u8, f.next() orelse continue, "file")) continue;
        total += (std.fmt.parseUnsigned(u64, f.next() orelse continue, 10) catch continue) * 1024;
    }
    return total;
}

/// The bytes `/var/lib/zethro/pool` holds on its file system, 0 when there is none.
fn poolBytes(c: *step.Ctx) !u64 {
    var dir = c.root.openDir(c.io, "var/lib/zethro/pool", .{}) catch |err|
        return if (err == error.FileNotFound) 0 else err;
    dir.close(c.io);
    const out = try c.must(&.{ "du", "-s", "-B1", "-x", "--", "/var/lib/zethro/pool" });
    const first = std.mem.sliceTo(out.stdout, '\t');
    return std.fmt.parseUnsigned(u64, first, 10) catch error.BadDuOutput;
}

/// True when a user session of type x11 or wayland runs (logind).
fn graphicalSession(c: *step.Ctx) !bool {
    const list = try c.run(&.{ "loginctl", "list-sessions", "--no-legend" });
    if (!list.ok) return false;
    var lines = std.mem.splitScalar(u8, list.stdout, '\n');
    while (lines.next()) |line| {
        var f = std.mem.tokenizeScalar(u8, line, ' ');
        const session = f.next() orelse continue;
        if (session.len > 16 or std.mem.indexOfNone(u8, session, "0123456789c") != null) continue;
        const show = try c.run(&.{
            "loginctl", "show-session", session, "-p", "Type", "-p", "Class",
        });
        if (!show.ok) continue;
        const graphical = std.mem.indexOf(u8, show.stdout, "Type=x11\n") != null or
            std.mem.indexOf(u8, show.stdout, "Type=wayland\n") != null;
        if (graphical and std.mem.indexOf(u8, show.stdout, "Class=user\n") != null) return true;
    }
    return false;
}

const Sample = std.AutoHashMapUnmanaged(u32, Proc);
const Proc = struct { ticks: u64, name: []const u8 };

fn cpu(c: *step.Ctx, r: *Report) !void {
    const before = try sample(c);
    try c.io.sleep(.fromSeconds(window_s), .awake);
    const after = try sample(c);
    // An empty sample proves nothing; it fails rather than passes.
    if (after.count() == 0) return r.add(.fail, id, "no process could be sampled", .{});
    // The doctor's own process is not the system's idle use.
    const own = try readProc(c, "proc/self/stat") orelse "";
    const own_pid = std.fmt.parseUnsigned(u32, std.mem.sliceTo(own, ' '), 10) catch 0;
    var busy: usize = 0;
    var it = after.iterator();
    while (it.next()) |e| {
        if (e.key_ptr.* == own_pid) continue;
        const was = before.get(e.key_ptr.*) orelse continue;
        const percent = share(was.ticks, e.value_ptr.ticks, window_s);
        if (percent <= cpu_percent) continue;
        busy += 1;
        // 09 sec. 5: the command line names the script, which is fixed rather than the check.
        const path = try std.fmt.allocPrint(c.arena, "proc/{d}/cmdline", .{e.key_ptr.*});
        const raw = readProc(c, path) catch null orelse "";
        var buf: [cmdline_max]u8 = undefined;
        try r.add(.fail, id, "{s} ({d}, {s}) used {d} percent CPU at idle", .{
            e.value_ptr.name, e.key_ptr.*, commandLine(&buf, raw), percent,
        });
    }
    if (busy == 0)
        try r.add(.ok, id, "no process above {d} percent CPU at idle", .{cpu_percent});
}

/// The most of a command line a report shows.
pub const cmdline_max = 200;

/// A `/proc/<pid>/cmdline` as one line: its arguments joined by spaces, any other control byte
/// as `?`, at most `cmdline_max` bytes; "no command line" for a kernel thread's empty one.
pub fn commandLine(buf: *[cmdline_max]u8, raw: []const u8) []const u8 {
    const line = std.mem.trimEnd(u8, raw, "\x00");
    if (line.len == 0) return "no command line";
    const n = @min(line.len, cmdline_max);
    for (line[0..n], buf[0..n]) |ch, *out| out.* = switch (ch) {
        0 => ' ',
        0x01...0x1f, 0x7f => '?',
        else => ch,
    };
    return buf[0..n];
}

/// Percent of one CPU between two tick counts over `seconds`; 0 for a zero window.
pub fn share(before: u64, after: u64, seconds: u64) u64 {
    if (seconds == 0) return 0;
    return (after -| before) * 100 / (seconds * ticks_per_s);
}

/// The content of a `/proc` file, or null when it does not exist. Read to its end: the kernel
/// reports a size of 0 for these files, so a read sized by `stat` gets nothing (E, D03.1).
pub fn readProc(c: *step.Ctx, rel: []const u8) !?[]const u8 {
    const file = c.root.openFile(c.io, rel, .{}) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    defer file.close(c.io);
    var buf: [4096]u8 = undefined;
    var reader = file.readerStreaming(c.io, &buf);
    return try reader.interface.allocRemaining(c.arena, .limited(step.max_file));
}

/// `utime + stime` of every process, by PID, with its name.
fn sample(c: *step.Ctx) !Sample {
    var out: Sample = .empty;
    var dir = c.root.openDir(c.io, "proc", .{ .iterate = true }) catch |err| switch (err) {
        error.FileNotFound => return out,
        else => return err,
    };
    defer dir.close(c.io);
    var it = dir.iterate();
    while (try it.next(c.io)) |e| {
        const pid = std.fmt.parseUnsigned(u32, e.name, 10) catch continue;
        const path = try std.fmt.allocPrint(c.arena, "proc/{d}/stat", .{pid});
        // A process may end between the listing and the read.
        const stat = readProc(c, path) catch continue orelse continue;
        const p = parseStat(stat) orelse continue;
        try out.put(c.arena, pid, .{ .ticks = p.ticks, .name = try c.arena.dupe(u8, p.name) });
    }
    return out;
}

/// The `btime` line of `/proc/stat`: the boot's time in seconds.
pub fn btimeOf(stat: []const u8) ?i64 {
    var lines = std.mem.splitScalar(u8, stat, '\n');
    while (lines.next()) |line| if (std.mem.startsWith(u8, line, "btime "))
        return std.fmt.parseInt(i64, std.mem.trim(u8, line[6..], " "), 10) catch null;
    return null;
}

/// 09 sec. 5 (D10.1 decision 2): the release file written after the boot.
pub fn updatedThisBoot(release_mtime: i64, btime: i64) bool {
    return release_mtime > btime;
}

/// Whether `zethro-update` ran during this boot, by `/etc/zethro/release`'s time.
fn updateThisBoot(c: *step.Ctx) !bool {
    const st = c.root.statFile(c.io, "etc/zethro/release", .{}) catch return false;
    const stat = try readProc(c, "proc/stat") orelse return false;
    const btime = btimeOf(stat) orelse return false;
    const secs: i64 = @intCast(@divFloor(st.mtime.nanoseconds, std.time.ns_per_s));
    return updatedThisBoot(secs, btime);
}

/// Whether the doctor's parent is `zethro-update`, of any version (09-testing sec. 5).
fn underUpdate(c: *step.Ctx) !bool {
    const stat = try readProc(c, "proc/self/stat") orelse return false;
    const parent = parentOf(stat) orelse return false;
    var buf: [32]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "proc/{d}/comm", .{parent});
    const comm = try readProc(c, path) orelse return false;
    return std.mem.eql(u8, std.mem.trimEnd(u8, comm, "\n"), "zethro-update");
}

/// The parent's pid of a `/proc/<pid>/stat` line: the second field after the last `)`.
pub fn parentOf(stat: []const u8) ?u32 {
    const close = std.mem.lastIndexOfScalar(u8, stat, ')') orelse return null;
    var f = std.mem.tokenizeScalar(u8, stat[close + 1 ..], ' ');
    _ = f.next() orelse return null;
    return std.fmt.parseUnsigned(u32, f.next() orelse return null, 10) catch null;
}

/// The name and `utime + stime` of a `/proc/<pid>/stat` line; the name may hold spaces and
/// parentheses, so the fields are counted after the last `)`.
pub fn parseStat(stat: []const u8) ?Proc {
    const open = std.mem.indexOfScalar(u8, stat, '(') orelse return null;
    const close = std.mem.lastIndexOfScalar(u8, stat, ')') orelse return null;
    if (close < open) return null;
    var f = std.mem.tokenizeScalar(u8, stat[close + 1 ..], ' ');
    var i: usize = 0;
    var ticks: u64 = 0;
    // After the name: state is field 3; utime and stime are fields 14 and 15.
    while (f.next()) |v| : (i += 1) {
        if (i == 11 or i == 12) ticks += std.fmt.parseUnsigned(u64, v, 10) catch return null;
        if (i == 12) return .{ .ticks = ticks, .name = stat[open + 1 .. close] };
    }
    return null;
}

test {
    _ = @import("resources_test.zig");
}
