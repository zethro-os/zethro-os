// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The phases of a matrix cell (09-testing sec. 3), split from `runner.zig` in D08.1: the
//! serial console followed against its expectations, a check over SSH, a screenshot and a
//! key press over QMP. Each returns the reason of a failure, or null.
//!
//! Invariants: every line logged passed through `expect.LineSplitter` (SC-04); the passphrase
//! is typed on the console's input and never logged; screenshots are written by QEMU at names
//! built here from the plan's stem.

const std = @import("std");
const Io = std.Io;
const expect = @import("expect.zig");
const qmp = @import("qmp.zig");
const remote = @import("remote.zig");
const serial = @import("serial.zig");
const Sink = @import("sink.zig").Sink;
const layout = @import("layout.zig");

pub const max_log = 64 * 1024 * 1024;
/// The longest wait on a silent console before the deadline is looked at again.
const poll_ms = 100;
const ssh_retry: Io.Duration = .fromSeconds(1);

/// One console phase's expectations: the first boot's, or the second's (09-testing MX-14).
pub const Console = struct {
    console: []const []const u8,
    answers: []const expect.Answer,
    ends: bool,
};
/// The forbids and the allows of the boot running, for the matcher.
pub const Rules = struct { forbids: []const []const u8, allows: []const []const u8 };

/// Where a cell's phases write, until when, and the console's input.
pub const Out = struct { sink: *Sink, raw: *Io.Writer, deadline: Io.Timestamp, input: Input };

/// The console's input, the passphrase typed at `unlock`, the start of the run (MX-06).
pub const Input = struct { file: ?Io.File, passphrase: ?[]const u8, start: Io.Timestamp };

/// Follows the console on `fd` until the `end` text, a forbidden line, the end of the
/// emulator or the deadline, copying it to `raw`; each line is matched as it arrives. Each
/// expectation met is logged with the seconds since the start (09-testing MX-06), each
/// `unlock` line met is answered with the passphrase on `input`, which is never logged, and
/// each `answer` line with its reply.
/// Returns the reason of a failure, or null.
pub fn consolePhase(
    io: Io,
    fd: std.posix.fd_t,
    spec: Console,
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
        const due = expect.answersDue(spec.answers, sink.matcher.next, typed);
        for (spec.answers[typed..][0..due]) |a| {
            const file = input.file orelse return "answer without the console's input";
            if (a.reply) |reply| {
                try sink.log.print("--- answer: {s}\n", .{reply});
                try file.writeStreamingAll(io, reply);
            } else {
                try sink.log.writeAll("--- unlock: passphrase typed on the serial console\n");
                try file.writeStreamingAll(io, input.passphrase.?);
            }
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
pub fn remotePhase(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    ssh: []const []const u8,
    phase: @FieldType(expect.Phase, "ssh"),
    rules: Rules,
    o: Out,
) !?[]const u8 {
    const sink = o.sink;
    const command = remote.command(phase.check);
    const argv = try std.mem.concat(arena, []const u8, &.{ ssh, command });
    sink.matcher = .phase(rules, phase.expects);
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
            // H-41: the doctor's 2 is warnings only; a failure is 1, and the cell's own
            // `forbid warn R-` judges which warning is allowed.
            const warned = phase.check == .doctor and code == 2;
            // H-46: the update's 1 is judged by the cell's `expect done` or its failure line.
            const failed = phase.check == .update and code == 1;
            if (code != 0 and !warned and !failed) return try std.fmt.allocPrint(
                arena,
                "the remote command exited with {d}",
                .{code},
            );
            return null;
        }
        if (pastDeadline(io, o.deadline)) return "time limit: SSH did not connect";
        try io.sleep(ssh_retry, .awake);
    }
}

/// The files of the layout check (09-testing MX-20), built by the runner.
pub const LayoutPaths = struct {
    dir: []const u8,
    disk: []const u8,
    scratch: []const u8,
    report: []const u8,
};

/// MX-20: the check `layout`, on the host: the disk copied out and compared with what was
/// written before the install; its result lines are matched as an SSH phase's are. Returns the
/// reason of a failure, or null.
pub fn layoutPhase(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    paths: LayoutPaths,
    phase: @FieldType(expect.Phase, "ssh"),
    rules: Rules,
    o: Out,
) !?[]const u8 {
    const sink = o.sink;
    sink.matcher = .phase(rules, phase.expects);
    try sink.log.print("--- on the host: {t}\n", .{phase.check});
    var out: Io.Writer.Allocating = .init(arena);
    const verdict = layout.verify(
        gpa,
        arena,
        io,
        &out.writer,
        paths.dir,
        paths.disk,
        paths.scratch,
        paths.report,
    ) catch |err| return try std.fmt.allocPrint(arena, "layout: {t}", .{err});
    if (verdict) |why| return try std.fmt.allocPrint(arena, "layout: {s}", .{why});
    var splitter: expect.LineSplitter = .{};
    try splitter.feed(out.written(), sink);
    try splitter.finish(sink);
    if (sink.forbidden != null) return "forbidden line in the layout output";
    if (!sink.matcher.done()) return "layout output incomplete";
    return null;
}

/// Saves the screen as `<cell>-<name>.png` over QMP. Returns the reason of a failure, or null.
pub fn screenshot(
    arena: std.mem.Allocator,
    io: Io,
    socket: []const u8,
    stem: []const u8,
    name: []const u8,
    o: Out,
) !?[]const u8 {
    const sink = o.sink;
    const path = try std.mem.concat(arena, u8, &.{ stem, name, ".png" });
    try sink.log.print("--- screendump: {s}\n", .{path});
    qmp.screendump(io, socket, path) catch |err|
        return try std.fmt.allocPrint(arena, "screendump {s}: {t}", .{ name, err });
    return null;
}

/// Presses `keys` over QMP. Returns the reason of a failure, or null.
pub fn press(
    arena: std.mem.Allocator,
    io: Io,
    socket: []const u8,
    keys: []const u8,
    o: Out,
) !?[]const u8 {
    const sink = o.sink;
    try sink.log.print("--- sendkey: {s}\n", .{keys});
    qmp.sendKey(io, socket, keys) catch |err|
        return try std.fmt.allocPrint(arena, "sendkey {s}: {t}", .{ keys, err });
    return null;
}

/// MX-16: waits `seconds` for a screen that writes nothing to the serial line; fails when
/// the wait would pass the deadline.
pub fn pause(io: Io, seconds: u16, o: Out) !?[]const u8 {
    try o.sink.log.print("--- sleep {d} s\n", .{seconds});
    try o.sink.log.flush();
    const until = Io.Timestamp.now(io, .awake).addDuration(.fromSeconds(seconds));
    if (until.nanoseconds > o.deadline.nanoseconds) return "time limit: sleep";
    try io.sleep(.fromSeconds(seconds), .awake);
    return null;
}

pub fn pastDeadline(io: Io, deadline: Io.Timestamp) bool {
    return Io.Timestamp.now(io, .awake).nanoseconds >= deadline.nanoseconds;
}
