// SPDX-License-Identifier: BSD-2-Clause
//! Runs one matrix cell (09-testing sec. 3): verifies the image against its SHA-256 (SC-07),
//! prepares a private copy of the firmware variables and a fresh disk, starts the emulator,
//! follows its serial log through the expectation file, runs the file's fixed check over SSH
//! when it asks, and reports in the manner of kernel 04-build-test sec. 7.3.
//!
//! Invariants: the emulator is killed on every path out of a run; every line logged or
//! shown passed through `expect.LineSplitter` (SC-04); files are written only under the
//! plan's output directory (SC-11).

const std = @import("std");
const Io = std.Io;
const expect = @import("expect.zig");

pub const max_log = 64 * 1024 * 1024;
const tail_lines = 40;
const poll: Io.Duration = .fromMilliseconds(100);
const ssh_retry: Io.Duration = .fromSeconds(5);

/// What `matrix.zig` validated and built. Every path is inside `out` except `expect`,
/// `image` and `vars.from`, which are read only.
pub const Plan = struct {
    name: []const u8,
    expect: []const u8,
    image: []const u8,
    sha256: [32]u8,
    out: []const u8,
    qemu: []const []const u8,
    ssh: ?[]const []const u8,
    vars: ?struct { from: []const u8, to: []const u8 },
    disk: []const u8,
    disk_gib: u16,
    timeout_s: ?u32,
    raw: []const u8,
    log: []const u8,
    qemu_txt: []const u8,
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
    if (spec.ssh != null and plan.ssh == null)
        return cannotRun(
            w,
            plan.name,
            "{s} has an SSH phase but the cell has no SSH options",
            .{plan.expect},
        );
    const same = verifyImage(gpa, io, plan.image, plan.sha256) catch |err|
        return cannotRun(w, plan.name, "{s}: {t}", .{ plan.image, err });
    if (!same) return cannotRun(
        w,
        plan.name,
        "{s}: SHA-256 differs from the pinned value",
        .{plan.image},
    );
    prepare(gpa, io, plan) catch |err|
        return cannotRun(w, plan.name, "preparing {s}: {t}", .{ plan.out, err });

    const qemu_out = Io.Dir.cwd().createFile(io, plan.qemu_txt, .{}) catch |err|
        return cannotRun(w, plan.name, "{s}: {t}", .{ plan.qemu_txt, err });
    defer qemu_out.close(io);
    var child = std.process.spawn(io, .{
        .argv = plan.qemu,
        .stdin = .ignore,
        .stdout = .{ .file = qemu_out },
        .stderr = .{ .file = qemu_out },
    }) catch |err| return cannotRun(w, plan.name, "{s}: {t}", .{ plan.qemu[0], err });
    defer child.kill(io);
    return boot(gpa, arena, io, w, plan, &spec, &child);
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
) !u8 {
    const log_file = try Io.Dir.cwd().createFile(io, plan.log, .{});
    defer log_file.close(io);
    var log_buf: [16 * 1024]u8 = undefined;
    var log: Io.File.Writer = .init(log_file, io, &log_buf);
    var sink: Sink = .{ .log = &log.interface, .matcher = .console(spec) };
    const start = Io.Timestamp.now(io, .awake);
    const deadline = start.addDuration(.fromSeconds(limitSeconds(spec.timeout_s, plan.timeout_s)));
    var failure = try consolePhase(io, child, plan.raw, spec, &sink, deadline);
    if (failure == null) if (spec.ssh) |check| {
        const argv = try std.mem.concat(arena, []const u8, &.{ plan.ssh.?, remoteCommand(check) });
        failure = try remotePhase(gpa, arena, io, argv, spec, &sink, deadline);
    };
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

/// True when the SHA-256 of the file at `path` equals `want` (SC-07).
pub fn verifyImage(gpa: std.mem.Allocator, io: Io, path: []const u8, want: [32]u8) !bool {
    const got = try sha256File(gpa, io, path);
    return std.mem.eql(u8, &got, &want);
}

/// The SHA-256 of the file at `path`, read in 1 MiB blocks.
pub fn sha256File(gpa: std.mem.Allocator, io: Io, path: []const u8) ![32]u8 {
    const file = try Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    const buf = try gpa.alloc(u8, 1 << 20);
    defer gpa.free(buf);
    var hash: std.crypto.hash.sha2.Sha256 = .init(.{});
    var offset: u64 = 0;
    while (true) {
        const n = try file.readPositional(io, &.{buf}, offset);
        if (n == 0) break;
        hash.update(buf[0..n]);
        offset += n;
    }
    var got: [32]u8 = undefined;
    hash.final(&got);
    return got;
}

/// Removes the files of an earlier run, copies the firmware variables so runs do not affect
/// each other, and creates a fresh disk.
fn prepare(gpa: std.mem.Allocator, io: Io, plan: Plan) !void {
    const cwd = Io.Dir.cwd();
    try cwd.createDirPath(io, plan.out);
    for ([_][]const u8{ plan.raw, plan.log, plan.disk }) |p| {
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

/// Follows the serial log until the `end` text, a forbidden line, the end of the emulator
/// or the deadline. Returns the reason of a failure, or null.
fn consolePhase(
    io: Io,
    child: *std.process.Child,
    raw_path: []const u8,
    spec: *const expect.Spec,
    sink: *Sink,
    deadline: Io.Timestamp,
) !?[]const u8 {
    const raw = (try openWhenCreated(io, child, raw_path, deadline)) orelse
        return "emulator wrote no console output";
    defer raw.close(io);
    var splitter: expect.LineSplitter = .{};
    var buf: [64 * 1024]u8 = undefined;
    var offset: u64 = 0;
    while (true) {
        // Checked before the read, so a zero read after an exit means the log is drained.
        const exited = ended(io, child);
        const n = try raw.readPositional(io, &.{&buf}, offset);
        offset += n;
        if (offset > max_log) return "log reached 64 MiB";
        try splitter.feed(buf[0..n], sink);
        if (sink.matcher.pending()) |want| _ = try splitter.flushIfContains(want, sink);
        // The log on disk follows the console while the cell runs, for whoever watches it.
        if (n > 0) try sink.log.flush();
        if (sink.forbidden != null) return "forbidden line";
        if (spec.ends and sink.matcher.done()) return null;
        if (n > 0) continue;
        if (exited) {
            try splitter.finish(sink);
            if (sink.forbidden != null) return "forbidden line";
            if (!spec.ends and sink.matcher.done()) return null;
            return "emulator ended before the expectations were met";
        }
        if (pastDeadline(io, deadline)) return "time limit";
        try io.sleep(poll, .awake);
    }
}

/// The fixed remote command of a check. ssh joins it into one string for the guest's shell,
/// so it is a constant and never holds data (SC-05).
pub fn remoteCommand(check: expect.Check) []const []const u8 {
    return switch (check) {
        .doctor => &.{"zethro-doctor"},
        .stage => &.{ "cat", "/etc/zethro/edition", "/etc/zethro/stage" },
    };
}

/// Runs the check over SSH, retrying while the guest does not accept the connection (ssh exit
/// status 255), then matches its output. Returns the reason of a failure, or null.
fn remotePhase(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    argv: []const []const u8,
    spec: *const expect.Spec,
    sink: *Sink,
    deadline: Io.Timestamp,
) !?[]const u8 {
    sink.matcher = .remote(spec);
    try sink.log.print("--- over SSH: {s}\n", .{argv[argv.len - 1]});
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

fn openWhenCreated(
    io: Io,
    child: *std.process.Child,
    path: []const u8,
    deadline: Io.Timestamp,
) !?Io.File {
    while (true) {
        return Io.Dir.cwd().openFile(io, path, .{}) catch |err| switch (err) {
            error.FileNotFound => {
                if (ended(io, child) or pastDeadline(io, deadline)) return null;
                try io.sleep(poll, .awake);
                continue;
            },
            else => return err,
        };
    }
}

fn pastDeadline(io: Io, deadline: Io.Timestamp) bool {
    return Io.Timestamp.now(io, .awake).nanoseconds >= deadline.nanoseconds;
}

/// Whether the emulator has ended, without reaping it, so `kill` and `wait` stay valid.
/// An unreadable state counts as ended: the run then finishes instead of waiting blind.
fn ended(io: Io, child: *const std.process.Child) bool {
    const pid = child.id orelse return true;
    var path_buf: [32]u8 = undefined;
    var stat_buf: [1024]u8 = undefined;
    const path = std.fmt.bufPrint(&path_buf, "/proc/{d}/stat", .{pid}) catch return true;
    const stat = Io.Dir.cwd().readFile(io, path, &stat_buf) catch return true;
    return statEnded(stat);
}

/// True when the text of `/proc/<pid>/stat` shows a process that has ended (zombie or
/// dead). The state follows the last `)`, since the command name may contain one.
pub fn statEnded(stat: []const u8) bool {
    const close = std.mem.lastIndexOfScalar(u8, stat, ')') orelse return true;
    const rest = std.mem.trimStart(u8, stat[close + 1 ..], " ");
    return rest.len == 0 or rest[0] == 'Z' or rest[0] == 'X';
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

const Tail = struct {
    buf: [tail_lines][expect.max_line]u8 = undefined,
    len: [tail_lines]usize = @splat(0),
    next: usize = 0,
    count: usize = 0,

    fn push(t: *Tail, text: []const u8) void {
        @memcpy(t.buf[t.next][0..text.len], text);
        t.len[t.next] = text.len;
        t.next = (t.next + 1) % tail_lines;
        t.count = @min(t.count + 1, tail_lines);
    }

    fn write(t: *const Tail, w: *Io.Writer) !void {
        for (0..t.count) |k| {
            const i = (t.next + tail_lines - t.count + k) % tail_lines;
            try w.print("    {s}\n", .{t.buf[i][0..t.len[i]]});
        }
    }
};

const testing = std.testing;

test "statEnded reads the state after the last parenthesis" {
    try testing.expect(!statEnded("4242 (qemu-system-x86) S 1 4242"));
    try testing.expect(statEnded("4242 (qemu-system-x86) Z 1 4242"));
    try testing.expect(!statEnded("4242 (a) Z (b) R 1"));
    try testing.expect(statEnded(""));
}

test "tail keeps the last 40 lines in order" {
    var t: Tail = .{};
    var name: [8]u8 = undefined;
    for (0..45) |i| t.push(try std.fmt.bufPrint(&name, "l{d}", .{i}));
    var out: [1024]u8 = undefined;
    var w: Io.Writer = .fixed(&out);
    try t.write(&w);
    try testing.expect(std.mem.startsWith(u8, w.buffered(), "    l5\n    l6\n"));
    try testing.expect(std.mem.endsWith(u8, w.buffered(), "    l44\n"));
}

test "remoteCommand: fixed commands per check" {
    try testing.expectEqualSlices([]const u8, &.{"zethro-doctor"}, remoteCommand(.doctor));
    const stage = remoteCommand(.stage);
    try testing.expectEqual(@as(usize, 3), stage.len);
    try testing.expectEqualStrings("cat", stage[0]);
    try testing.expectEqualStrings("/etc/zethro/edition", stage[1]);
    try testing.expectEqualStrings("/etc/zethro/stage", stage[2]);
    // 09-testing sec. 2: the stage files, then stage 2 again through the test sudoers entry.
    const setup = remoteCommand(.setup);
    try testing.expectEqualSlices([]const u8, stage, setup[0..3]);
    try testing.expectEqualSlices([]const u8, &.{ "&&", "sudo", "-n", sbin_setup }, setup[3..]);
}

test "sha256File hashes a file" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "f", .data = "abc" });
    var path_buf: [4096]u8 = undefined;
    const n = try tmp.dir.realPathFile(testing.io, "f", &path_buf);
    const got = try sha256File(testing.allocator, testing.io, path_buf[0..n]);
    var want: [32]u8 = undefined;
    _ = try std.fmt.hexToBytes(
        &want,
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    );
    try testing.expectEqualSlices(u8, &want, &got);
}

test "limitSeconds takes the shorter of the file's and the cell's limit" {
    try testing.expectEqual(@as(u32, 900), limitSeconds(3600, 900));
    try testing.expectEqual(@as(u32, 300), limitSeconds(300, 900));
    try testing.expectEqual(@as(u32, 3600), limitSeconds(3600, null));
}
