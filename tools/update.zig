// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `zethro-update` (08-pipeline sec. 4, ZU-01): the system's processes with the system path,
//! `C.UTF-8` and no questions from apt, as `zethro-setup` runs them; the work is `update/run.zig`.
//!
//! Invariants: runs as root only; every command by argument vector (SC-05).

const std = @import("std");
const Io = std.Io;
const step = @import("setup/step.zig");
const args = @import("args.zig");
const run = @import("update/run.zig");

const System = struct {
    gpa: std.mem.Allocator,
    io: Io,
    env: *const std.process.Environ.Map,

    fn exec(
        ptr: *anyopaque,
        arena: std.mem.Allocator,
        argv: []const []const u8,
    ) anyerror!step.Output {
        const s: *System = @ptrCast(@alignCast(ptr));
        const res = try std.process.run(s.gpa, s.io, .{
            .argv = argv,
            .environ_map = s.env,
            .stdout_limit = .limited(16 << 20),
            .stderr_limit = .limited(16 << 20),
        });
        defer s.gpa.free(res.stdout);
        defer s.gpa.free(res.stderr);
        return .{
            .ok = res.term.success(),
            .code = switch (res.term) {
                .exited => |c| c,
                else => 255,
            },
            .stdout = try arena.dupe(u8, res.stdout),
            .stderr = try arena.dupe(u8, res.stderr),
        };
    }
};

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const arena = init.arena.allocator();
    var out_buf: [4096]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), io, &out_buf);
    const out = &stdout.interface;
    const m = run.mode((try init.minimal.args.toSlice(arena))[1..]) orelse {
        try out.writeAll(run.usage);
        try out.flush();
        return 2;
    };
    if (m == .help) {
        try out.writeAll(run.usage);
        try out.flush();
        return 0;
    }
    if (std.os.linux.geteuid() != 0) {
        try args.notRoot(out, "zethro-update");
        try out.flush();
        return 3;
    }
    var root = try Io.Dir.cwd().openDir(io, "/", .{});
    defer root.close(io);
    var env: std.process.Environ.Map = .init(arena);
    try env.put("PATH", "/usr/sbin:/usr/bin:/sbin:/bin");
    try env.put("LANG", "C.UTF-8");
    try env.put("DEBIAN_FRONTEND", "noninteractive");
    try env.put("NEEDRESTART_SUSPEND", "1");
    var system: System = .{ .gpa = init.gpa, .io = io, .env = &env };
    var discard_buf: [256]u8 = undefined;
    var discard: Io.Writer.Discarding = .init(&discard_buf);
    var c: step.Ctx = .{
        .arena = arena,
        .io = io,
        .root = root,
        .root_path = "/",
        .sys = .{ .ptr = &system, .runFn = System.exec },
        .log = &discard.writer,
        .edition = .server,
        .firmware = .bios,
    };
    const code = run.main(&c, out, m) catch |err| blk: {
        try out.print("zethro-update: FAIL {t}\n", .{err});
        break :blk 1;
    };
    try out.flush();
    return code;
}

test {
    _ = run;
}
