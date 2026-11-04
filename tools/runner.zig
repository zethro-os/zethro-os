// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Runs one matrix cell (09-testing sec. 3): verifies the image against its SHA-256 (SC-07),
//! prepares a private copy of the firmware variables and a fresh disk on the run tmpfs
//! (MX-03), starts the emulator, follows its serial console through a pipe and the
//! expectation file, typing the passphrase at `unlock`, then runs the file's phases in order,
//! each command over SSH (`remote.zig`), each screenshot or key press over QMP (`qmp.zig`),
//! and reports in the manner of kernel 04-build-test sec. 7.3.
//!
//! Invariants: the emulator's process group is killed on every path out of a run, signals
//! included (`cleanup.zig`), and the cell's directory on the run tmpfs removed after it;
//! every line logged or shown passed through `expect.LineSplitter` (SC-04); files are
//! written only under the plan's output directory and that run directory (SC-11),
//! screenshots by QEMU at names the runner built.

const std = @import("std");
const Io = std.Io;
const expect = @import("expect.zig");
const qmp = @import("qmp.zig");
const sha256 = @import("sha256.zig");
const serial = @import("serial.zig");
const host = @import("host.zig");
const cleanup = @import("cleanup.zig");
const sockets = @import("sockets.zig");
const phases = @import("phases.zig");
const layout = @import("layout.zig");
const Console = phases.Console;
const Rules = phases.Rules;
const sink_mod = @import("sink.zig");
const Sink = sink_mod.Sink;
pub const Tail = sink_mod.Tail;

/// What `matrix.zig` validated and built. Every path is inside `out` except `expect`,
/// `image` and `vars.from`, which are read only, and `disk`, inside `run_dir`.
pub const Plan = struct {
    name: []const u8,
    expect: []const u8,
    image: []const u8,
    sha256: [32]u8,
    out: []const u8,
    qemu: []const []const u8,
    ssh: ?[]const []const u8,
    vars: ?struct { from: []const u8, to: []const u8 },
    /// The tmpfs of throwaway disks, and the cell's directory in it (MX-03).
    run: []const u8,
    run_dir: []const u8,
    disk: []const u8,
    /// 09-testing MX-16: the second disk, inside `run_dir`, or null.
    disk2: ?[]const u8 = null,
    disk_gib: u16,
    /// 09-testing MX-20: the first disk is made by `layout.zig`, and checked after the install.
    keep: bool = false,
    timeout_s: ?u32,
    raw: []const u8,
    log: []const u8,
    qemu_txt: []const u8,
    /// 09-testing MX-02: the connection log.
    sockets: []const u8,
    /// The QMP socket and the start of each screenshot's file name (09-testing sec. 3).
    qmp: []const u8,
    screen_stem: []const u8,
    /// The passphrase typed at each `unlock` line, never logged (09-testing sec. 3).
    passphrase: ?[]const u8 = null,
    /// 09-testing sec. 3: what `@VERSION@` stands for, or null.
    version: ?[]const u8 = null,
};

/// The paths of the layout check of one cell (09-testing MX-20): the run directory with
/// before.txt, the disk, the scratch raw copy and the report of both tables, in `out`.
pub fn layoutPathsOf(arena: std.mem.Allocator, plan: Plan) phases.LayoutPaths {
    const scratch = std.fmt.allocPrint(arena, "{s}/{s}.after.raw", .{ plan.out, plan.name });
    const report = std.fmt.allocPrint(arena, "{s}/{s}.layout.txt", .{ plan.out, plan.name });
    return .{
        .dir = plan.run_dir,
        .disk = plan.disk,
        .scratch = scratch catch plan.out,
        .report = report catch plan.out,
    };
}

/// Runs `plan` and writes the report to `w`. Returns the exit status: 0 passed, 1 failed,
/// 2 could not run. Returned errors are those of `w`, the log file and memory.
pub fn run(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    plan: Plan,
) !u8 {
    const limit: Io.Limit = .limited(expect.max_file_bytes + 1);
    const file = Io.Dir.cwd().readFileAlloc(io, plan.expect, arena, limit) catch |err|
        return cannotRun(w, plan.name, "{s}: {t}", .{ plan.expect, err });
    // 09-testing sec. 3: the parts a file includes, beside it.
    const beside = std.fs.path.dirname(plan.expect) orelse ".";
    var parts = Io.Dir.cwd().openDir(io, beside, .{}) catch |err|
        return cannotRun(w, plan.name, "{s}: {t}", .{ plan.expect, err });
    defer parts.close(io);
    const expanded = expect.expand(arena, io, parts, file) catch |err|
        return cannotRun(w, plan.name, "{s}: include: {t}", .{ plan.expect, err });
    const text = if (plan.version) |v| expect.withVersion(arena, expanded, v) catch |err|
        return cannotRun(w, plan.name, "--version: {t}", .{err}) else expanded;
    var line_no: usize = 0;
    const spec = expect.parse(gpa, text, &line_no) catch |err|
        return cannotRun(w, plan.name, "{s}:{d}: {t}", .{ plan.expect, line_no, err });
    defer spec.deinit(gpa);
    if (mismatch(&spec, plan)) |why|
        return cannotRun(w, plan.name, "{s} {s}", .{ plan.expect, why });
    const same = sha256.matches(gpa, io, .cwd(), plan.image, plan.sha256) catch |err|
        return cannotRun(w, plan.name, "{s}: {t}", .{ plan.image, err });
    const differs = "{s}: SHA-256 differs from the pinned value";
    if (!same) return cannotRun(w, plan.name, differs, .{plan.image});
    const no_tmpfs = "{s} is not a tmpfs (09-testing MX-03, tests/matrix/README.md)";
    if (!(host.onTmpfs(io, gpa, plan.run) catch false))
        return cannotRun(w, plan.name, no_tmpfs, .{plan.run});
    prepare(gpa, io, plan) catch |err|
        return cannotRun(w, plan.name, "preparing {s}: {t}", .{ plan.out, err });
    defer Io.Dir.cwd().deleteTree(io, plan.run_dir) catch {};
    const qemu_out = Io.Dir.cwd().createFile(io, plan.qemu_txt, .{}) catch |err|
        return cannotRun(w, plan.name, "{s}: {t}", .{ plan.qemu_txt, err });
    defer qemu_out.close(io);
    // 09-testing sec. 3: QEMU dies with the runner, in its own group, cleaned up on signals.
    var child = std.process.spawn(io, .{
        .argv = try std.mem.concat(arena, []const u8, &.{ &cleanup.pdeathsig, plan.qemu }),
        // The serial console's input, for the passphrase of an encrypted cell.
        .stdin = if (plan.passphrase != null) .pipe else .ignore,
        .stdout = .pipe,
        .stderr = .{ .file = qemu_out },
        .pgid = 0,
    }) catch |err| return cannotRun(w, plan.name, "{s}: {t}", .{ plan.qemu[0], err });
    // The console is the runner's to close: `kill` would close it under the drain.
    const console = child.stdout.?;
    child.stdout = null;
    defer console.close(io);
    const keyboard = child.stdin;
    child.stdin = null;
    defer if (keyboard) |k| k.close(io);
    defer child.kill(io);
    cleanup.arm(child.id.?, plan.disk, plan.run_dir) catch |err|
        return cannotRun(w, plan.name, "{s}: {t}", .{ plan.run_dir, err });
    defer cleanup.disarm();
    return boot(gpa, arena, io, w, plan, &spec, &child, console, keyboard);
}

/// What the expectation file needs and the cell lacks, or null.
fn mismatch(spec: *const expect.Spec, plan: Plan) ?[]const u8 {
    if (spec.has(null) and plan.ssh == null)
        return "has an SSH phase but the cell has no SSH options";
    if (spec.has(.layout) and !plan.keep)
        return "has the check layout but the cell does not keep a layout";
    if (spec.hasUnlock() and plan.passphrase == null)
        return "has an unlock line but the cell has no passphrase";
    return null;
}

/// The phases and the verdict, with the emulator running.
fn boot(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    plan: Plan,
    spec: *const expect.Spec,
    child: *std.process.Child,
    console: Io.File,
    keyboard: ?Io.File,
) !u8 {
    const log_file = try Io.Dir.cwd().createFile(io, plan.log, .{});
    defer log_file.close(io);
    var log_buf: [16 * 1024]u8 = undefined;
    var log: Io.File.Writer = .init(log_file, io, &log_buf);
    const raw_file = try Io.Dir.cwd().createFile(io, plan.raw, .{});
    defer raw_file.close(io);
    var raw_buf: [16 * 1024]u8 = undefined;
    var raw: Io.File.Writer = .init(raw_file, io, &raw_buf);
    var sink: Sink = .{ .log = &log.interface, .matcher = .console(spec) };
    // 09-testing MX-02: the emulator's sockets, looked at each second while the cell runs.
    const sockets_file = try Io.Dir.cwd().createFile(io, plan.sockets, .{});
    defer sockets_file.close(io);
    var sock_buf: [4096]u8 = undefined;
    var sock_w: Io.File.Writer = .init(sockets_file, io, &sock_buf);
    var verdict: sockets.Verdict = .{};
    var stop_watch: std.atomic.Value(bool) = .init(false);
    var watcher = try io.concurrent(sockets.watch, .{
        gpa, io, child.id.?, &sock_w.interface, &stop_watch, &verdict,
    });
    defer {
        stop_watch.store(true, .release);
        watcher.await(io) catch {};
    }
    const start = Io.Timestamp.now(io, .awake);
    const deadline = start.addDuration(.fromSeconds(limitSeconds(spec.timeout_s, plan.timeout_s)));
    const input: phases.Input = .{
        .file = keyboard,
        .passphrase = plan.passphrase,
        .start = start,
    };
    const failure = try cellPhases(gpa, arena, io, plan, spec, child, console.handle, .{
        .sink = &sink,
        .raw = &raw.interface,
        .deadline = deadline,
        .input = input,
    });
    try log.interface.flush();
    return verdictOf(io, w, plan, failure, &sink, &verdict, start);
}

/// The report: `ok` with the seconds, or `FAIL` with the reason, a socket of MX-02 failing a
/// cell that passed otherwise.
fn verdictOf(
    io: Io,
    w: *Io.Writer,
    plan: Plan,
    failure: ?[]const u8,
    sink: *Sink,
    verdict: *sockets.Verdict,
    start: Io.Timestamp,
) !u8 {
    const bad_socket = verdict.bad.load(.acquire);
    const socket_reason: ?[]const u8 = if (bad_socket) "a socket not on loopback (MX-02)" else null;
    const reason = failure orelse socket_reason;
    const why = reason orelse {
        const seconds = start.durationTo(Io.Timestamp.now(io, .awake)).toSeconds();
        try w.print("ok   {s} {d}s\n", .{ plan.name, seconds });
        return 0;
    };
    try w.print("FAIL {s}: {s}\n", .{ plan.name, why });
    if (sink.matcher.pending()) |p| try w.print("  first unmet: {s}\n", .{p});
    if (sink.forbidden) |f| try w.print("  forbidden: {s}\n", .{f});
    if (bad_socket) try w.print("  socket: {s}", .{verdict.first[0..verdict.first_len]});
    try w.print("  log: {s}\n  last lines:\n", .{plan.log});
    try sink.tail.write(w);
    return 1;
}

const Out = phases.Out;

/// The first console phase, then the file's phases in order; the emulator killed after them.
fn cellPhases(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    plan: Plan,
    spec: *const expect.Spec,
    child: *std.process.Child,
    fd: std.posix.fd_t,
    o: Out,
) !?[]const u8 {
    const first: Console = .{ .console = spec.console, .unlocks = spec.unlocks, .ends = spec.ends };
    var failure = try phases.consolePhase(io, fd, first, o.sink, o.raw, o.deadline, o.input);
    // The rest of the console goes to the raw log until the emulator ends or a reboot takes
    // it back, so the guest never waits on a full pipe while the phases run.
    var stop_drain: std.atomic.Value(bool) = .init(false);
    var drain = try io.concurrent(serial.drainUntil, .{ fd, o.raw, &stop_drain });
    defer {
        child.kill(io);
        stop_drain.store(true, .release);
        drain.await(io) catch {};
    }
    // MX-14: the allows of the boot the phases run in.
    var rules: Rules = .{ .forbids = spec.forbids, .allows = spec.allows };
    for (spec.phases) |phase| {
        if (failure != null) break;
        failure = switch (phase) {
            .ssh => |s| if (s.check == .layout)
                try phases.layoutPhase(gpa, arena, io, layoutPathsOf(arena, plan), s, rules, o)
            else
                try phases.remotePhase(gpa, arena, io, plan.ssh.?, s, rules, o),
            .screendump => |n| try phases.screenshot(arena, io, plan.qmp, plan.screen_stem, n, o),
            .sendkey => |keys| try phases.press(arena, io, plan.qmp, keys, o),
            .sleep => |n| try phases.pause(io, n, o),
            .reboot => |b| blk: {
                stop_drain.store(true, .release);
                drain.await(io) catch {};
                rules = .{ .forbids = spec.forbids, .allows = b.allows };
                const f = try reboot(arena, io, plan.qmp, fd, b, rules, o);
                stop_drain.store(false, .release);
                drain = try io.concurrent(serial.drainUntil, .{ fd, o.raw, &stop_drain });
                break :blk f;
            },
        };
    }
    return failure;
}

/// MX-14: the guest reset over QMP, then the second boot's console phase under its rules.
fn reboot(
    arena: std.mem.Allocator,
    io: Io,
    socket: []const u8,
    fd: std.posix.fd_t,
    b: expect.Boot,
    rules: Rules,
    o: Out,
) !?[]const u8 {
    if (b.reset) {
        try o.sink.log.writeAll("--- reboot: the guest reset over QMP\n");
        qmp.reset(io, socket) catch |err|
            return try std.fmt.allocPrint(arena, "reset: {t}", .{err});
    } else try o.sink.log.writeAll("--- follow: the console goes on\n");
    const m = .{ .console = b.console, .forbids = rules.forbids, .allows = rules.allows };
    o.sink.matcher = .console(m);
    const second: Console = .{ .console = b.console, .unlocks = b.unlocks, .ends = true };
    return phases.consolePhase(io, fd, second, o.sink, o.raw, o.deadline, o.input);
}

fn cannotRun(w: *Io.Writer, name: []const u8, comptime fmt: []const u8, args: anytype) !u8 {
    try w.print("could not run {s}: " ++ fmt ++ "\n", .{name} ++ args);
    return 2;
}

/// The run's limit: the expectation file's, or the cell's when that is shorter.
pub fn limitSeconds(file_s: u32, cell_s: ?u32) u32 {
    return if (cell_s) |c| @min(file_s, c) else file_s;
}

/// Removes the files of an earlier run, copies the firmware variables so runs do not affect
/// each other, and creates a fresh disk in the cell's directory on the run tmpfs.
fn prepare(gpa: std.mem.Allocator, io: Io, plan: Plan) !void {
    const cwd = Io.Dir.cwd();
    try cwd.createDirPath(io, plan.out);
    // A run that ended without its cleanup leaves the cell's directory behind.
    cwd.deleteTree(io, plan.run_dir) catch {};
    try cwd.createDirPath(io, plan.run_dir);
    for ([_][]const u8{ plan.raw, plan.log, plan.qmp }) |p| {
        cwd.deleteFile(io, p) catch |err| switch (err) {
            error.FileNotFound => {},
            else => return err,
        };
    }
    if (plan.vars) |v| try cwd.copyFile(v.from, cwd, v.to, io, .{});
    var size_buf: [8]u8 = undefined;
    const size = try std.fmt.bufPrint(&size_buf, "{d}G", .{plan.disk_gib});
    if (plan.keep) try layout.build(gpa, io, plan.run_dir, plan.disk);
    for ([_]?[]const u8{ if (plan.keep) null else plan.disk, plan.disk2 }) |d| {
        const res = try std.process.run(gpa, io, .{
            .argv = &.{ "qemu-img", "create", "-q", "-f", "qcow2", d orelse continue, size },
        });
        defer gpa.free(res.stdout);
        defer gpa.free(res.stderr);
        if (!res.term.success()) return error.QemuImgFailed;
    }
}

test {
    _ = @import("runner_test.zig");
}
