// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! A build-machine tool run for the image builder (08-pipeline sec. 2), by argument vector
//! (ZT-03), its errors shown escaped (SC-04).

const std = @import("std");
const Io = std.Io;

pub const max_tool_output = 64 << 20;

/// Runs a tool and returns its standard output; a failure shows the tool's standard error,
/// escaped (SC-04), and returns error.ToolFailed.
pub fn runTool(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    argv: []const []const u8,
) ![]const u8 {
    return runToolEnv(gpa, arena, io, w, argv, null);
}

/// As `runTool`, with the environment `env` instead of this process's.
pub fn runToolEnv(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    argv: []const []const u8,
    env: ?*const std.process.Environ.Map,
) ![]const u8 {
    const res = try std.process.run(gpa, io, .{
        .argv = argv,
        .environ_map = env,
        .stdout_limit = .limited(max_tool_output),
        .stderr_limit = .limited(max_tool_output),
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    if (!res.term.success()) {
        try w.print(
            "image: {s} failed ({f}):\n{f}\n",
            .{ argv[0], res.term, std.ascii.hexEscape(res.stderr, .upper) },
        );
        return error.ToolFailed;
    }
    return arena.dupe(u8, res.stdout);
}
