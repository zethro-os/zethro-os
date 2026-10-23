// SPDX-License-Identifier: BSD-2-Clause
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
const remote = @import("remote.zig");
const sha256 = @import("sha256.zig");
const serial = @import("serial.zig");
const host = @import("host.zig");
const cleanup = @import("cleanup.zig");

pub const max_log = 64 * 1024 * 1024;
const tail_lines = 40;
/// The longest wait on a silent console before the deadline is looked at again.
const poll_ms = 100;
const ssh_retry: Io.Duration = .fromSeconds(1);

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
    disk_gib: u16,
    timeout_s: ?u32,
    raw: []const u8,
    log: []const u8,
    qemu_txt: []const u8,
    /// The QMP socket and the start of each screenshot's file name (09-testing sec. 3).
    qmp: []const u8,
    screen_stem: []const u8,
    /// The passphrase typed at each `unlock` line, never logged (09-testing sec. 3).
    passphrase: ?[]const u8 = null,
};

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
    const text = Io.Dir.cwd().readFileAlloc(io, plan.expect, arena, limit) catch |err|
        return cannotRun(w, plan.name, "{s}: {t}", .{ plan.expect, err });
    var line_no: usize = 0;
    const spec = expect.parse(gpa, text, &line_no) catch |err|
        return cannotRun(w, plan.name, "{s}:{d}: {t}", .{ plan.expect, line_no, err });
    defer spec.deinit(gpa);
    if (mismatch(&spec, plan)) |why|
        return cannotRun(w, plan.name, "{s} {s}", .{ plan.expect, why });
    const same = sha256.matches(gpa, io, .cwd(), plan.image, plan.sha256) catch |err|
        return cannotRun(w, plan.name, "{s}: {t}", .{ plan.image, err });
    if (!same) return cannotRun(
        w,
        plan.name,
        "{s}: SHA-256 differs from the pinned value",
        .{plan.image},
    );
    if (!(host.onTmpfs(io, gpa, plan.run) catch false)) return cannotRun(
        w,
        plan.name,
        "{s} is not a tmpfs (09-testing MX-03, tests/matrix/README.md)",
        .{plan.run},
    );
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
    if (spec.hasSsh() and plan.ssh == null)
        return "has an SSH phase but the cell has no SSH options";
    if (spec.hasUnlock() and plan.passphrase == null)
        return "has an unlock line but the cell has no passphrase";
    return null;
}

/// The two phases and the verdict, with the emulator running.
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
    const start = Io.Timestamp.now(io, .awake);
    const deadline = start.addDuration(.fromSeconds(limitSeconds(spec.timeout_s, plan.timeout_s)));
    const input: Input = .{ .file = keyboard, .passphrase = plan.passphrase, .start = start };
    const fd = console.handle;
    var failure = try consolePhase(io, fd, spec, &sink, &raw.interface, deadline, input);
    // The rest of the console goes to the raw log until the emulator ends, so the guest
    // never waits on a full pipe while the phases run.
    var drain = try io.concurrent(serial.drain, .{ console.handle, &raw.interface });
    defer {
        child.kill(io);
        drain.await(io) catch {};
    }
    for (spec.phases) |phase| {
        if (failure != null) break;
        failure = switch (phase) {
            .ssh => |s| try remotePhase(gpa, arena, io, plan, s, spec, &sink, deadline),
            .screendump => |name| try screenshot(arena, io, plan, name, &sink),
            .sendkey => |keys| try press(arena, io, plan, keys, &sink),
        };
    }
    try log.interface.flush();
    if (failure) |reason| {
        try w.print("FAIL {s}: {s}\n", .{ plan.name, reason });
        if (sink.matcher.pending()) |p| try w.print("  first unmet: {s}\n", .{p});
        if (sink.forbidden) |f| try w.print("  forbidden: {s}\n", .{f});
        try w.print("  log: {s}\n  last lines:\n", .{plan.log});
        try sink.tail.write(w);
        return 1;
    }
    const seconds = start.durationTo(Io.Timestamp.now(io, .awake)).toSeconds();
    try w.print("ok   {s} {d}s\n", .{ plan.name, seconds });
    return 0;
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
    const res = try std.process.run(gpa, io, .{
        .argv = &.{ "qemu-img", "create", "-q", "-f", "qcow2", plan.disk, size },
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    if (!res.term.success()) return error.QemuImgFailed;
}

/// The console's input, the passphrase typed at `unlock`, the start of the run (MX-06).
const Input = struct { file: ?Io.File, passphrase: ?[]const u8, start: Io.Timestamp };

/// Follows the console on `fd` until the `end` text, a forbidden line, the end of the
/// emulator or the deadline, copying it to `raw`; each line is matched as it arrives. Each
/// expectation met is logged with the seconds since the start (09-testing MX-06), and each
/// `unlock` line met is answered with the passphrase on `input`, which is never logged.
/// Returns the reason of a failure, or null.
fn consolePhase(
    io: Io,
    fd: std.posix.fd_t,
    spec: *const expect.Spec,
    sink: *Sink,
    raw: *Io.Writer,
    deadline: Io.Timestamp,
    input: Input,
) !?[]const u8 {
    var splitter: expect.LineSplitter = .{};
    var typed: usize = 0;
    var buf: [64 * 1024]u8 = undefined;
    var total: u64 = 0;
    while (true) {
        if (pastDeadline(io, deadline)) return "time limit";
        const n = switch (try serial.readSome(fd, &buf, poll_ms)) {
            .timeout => continue,
            .data => |n| n,
            .closed => {
                try splitter.finish(sink);
                if (sink.forbidden != null) return "forbidden line";
                if (!spec.ends and sink.matcher.done()) return null;
                if (total == 0) return "emulator wrote no console output";
                return "emulator ended before the expectations were met";
            },
        };
        total += n;
        if (total > max_log) return "log reached 64 MiB";
        try raw.writeAll(buf[0..n]);
        const before = sink.matcher.next;
        try splitter.feed(buf[0..n], sink);
        if (sink.matcher.pending()) |want| _ = try splitter.flushIfContains(want, sink);
        const seconds = input.start.durationTo(Io.Timestamp.now(io, .awake)).toSeconds();
        for (spec.console[before..sink.matcher.next]) |met|
            try sink.log.print("--- at {d} s: {s}\n", .{ seconds, met });
        for (0..expect.unlocksDue(spec.unlocks, sink.matcher.next, typed)) |_| {
            try sink.log.writeAll("--- unlock: passphrase typed on the serial console\n");
            const file = input.file orelse return "unlock without the console's input";
            try file.writeStreamingAll(io, input.passphrase.?);
            try file.writeStreamingAll(io, "\n");
            typed += 1;
        }
        // The log on disk follows the console while the cell runs, for whoever watches it.
        try sink.log.flush();
        if (sink.forbidden != null) return "forbidden line";
        if (spec.ends and sink.matcher.done()) return null;
    }
}

/// Runs the check over SSH, retrying while the guest does not accept the connection (ssh exit
/// status 255), then matches its output. Returns the reason of a failure, or null.
fn remotePhase(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    plan: Plan,
    phase: @FieldType(expect.Phase, "ssh"),
    spec: *const expect.Spec,
    sink: *Sink,
    deadline: Io.Timestamp,
) !?[]const u8 {
    const command = remote.command(phase.check);
    const argv = try std.mem.concat(arena, []const u8, &.{ plan.ssh.?, command });
    sink.matcher = .phase(spec, phase.expects);
    try sink.log.print("--- over SSH: {t}\n", .{phase.check});
    while (true) {
        const res = std.process.run(gpa, io, .{
            .argv = argv,
            .stdout_limit = .limited(1 << 20),
            .stderr_limit = .limited(1 << 20),
        }) catch |err| return try std.fmt.allocPrint(arena, "ssh: {t}", .{err});
        defer gpa.free(res.stdout);
        defer gpa.free(res.stderr);
        const code = switch (res.term) {
            .exited => |c| c,
            else => return "ssh ended by a signal",
        };
        if (code != 255) {
            var splitter: expect.LineSplitter = .{};
            try splitter.feed(res.stdout, sink);
            try splitter.finish(sink);
            if (sink.forbidden != null) return "forbidden line in the SSH output";
            if (!sink.matcher.done()) return "SSH output incomplete";
            if (code != 0) return try std.fmt.allocPrint(
                arena,
                "the remote command exited with {d}",
                .{code},
            );
            return null;
        }
        if (pastDeadline(io, deadline)) return "time limit: SSH did not connect";
        try io.sleep(ssh_retry, .awake);
    }
}

/// Saves the screen as `<cell>-<name>.png` over QMP. Returns the reason of a failure, or null.
fn screenshot(
    arena: std.mem.Allocator,
    io: Io,
    plan: Plan,
    name: []const u8,
    sink: *Sink,
) !?[]const u8 {
    const path = try std.mem.concat(arena, u8, &.{ plan.screen_stem, name, ".png" });
    try sink.log.print("--- screendump: {s}\n", .{path});
    qmp.screendump(io, plan.qmp, path) catch |err|
        return try std.fmt.allocPrint(arena, "screendump {s}: {t}", .{ name, err });
    return null;
}

/// Presses `keys` over QMP. Returns the reason of a failure, or null.
fn press(arena: std.mem.Allocator, io: Io, plan: Plan, keys: []const u8, sink: *Sink) !?[]const u8 {
    try sink.log.print("--- sendkey: {s}\n", .{keys});
    qmp.sendKey(io, plan.qmp, keys) catch |err|
        return try std.fmt.allocPrint(arena, "sendkey {s}: {t}", .{ keys, err });
    return null;
}

fn pastDeadline(io: Io, deadline: Io.Timestamp) bool {
    return Io.Timestamp.now(io, .awake).nanoseconds >= deadline.nanoseconds;
}

/// Receives escaped lines: logs them, keeps the last 40 for the report, matches them.
const Sink = struct {
    log: *Io.Writer,
    matcher: expect.Matcher,
    forbidden: ?[]const u8 = null,
    tail: Tail = .{},

    pub fn line(s: *Sink, text: []const u8) !void {
        try s.log.writeAll(text);
        try s.log.writeByte('\n');
        s.tail.push(text);
        if (s.forbidden == null) s.forbidden = s.matcher.feed(text);
    }
};

pub const Tail = struct {
    buf: [tail_lines][expect.max_line]u8 = undefined,
    len: [tail_lines]usize = @splat(0),
    next: usize = 0,
    count: usize = 0,

    pub fn push(t: *Tail, text: []const u8) void {
        @memcpy(t.buf[t.next][0..text.len], text);
        t.len[t.next] = text.len;
        t.next = (t.next + 1) % tail_lines;
        t.count = @min(t.count + 1, tail_lines);
    }

    pub fn write(t: *const Tail, w: *Io.Writer) !void {
        for (0..t.count) |k| {
            const i = (t.next + tail_lines - t.count + k) % tail_lines;
            try w.print("    {s}\n", .{t.buf[i][0..t.len[i]]});
        }
    }
};

test {
    _ = @import("runner_test.zig");
}
