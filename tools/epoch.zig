// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The commit date of 08-pipeline PB-01, read by the tool that needs it when it runs, never
//! by the build's configuration: `git log -1 --format=%ct` in the repository, and without
//! git or outside a repository the build's `SOURCE_DATE_EPOCH`.
//!
//! Invariants: a date is decimal seconds of at most ten digits before it is used (SC-01);
//! git runs by argument vector (ZT-03); no git, or no repository, is no date, not an error.

const std = @import("std");
const Io = std.Io;

/// The decimal seconds of a date, at most ten digits, or null.
pub fn valid(s: []const u8) ?[]const u8 {
    if (s.len == 0 or s.len > 10) return null;
    for (s) |c| if (!std.ascii.isDigit(c)) return null;
    return s;
}

/// git's answer when it is a date, else the environment's when it is one, else null.
pub fn choose(git: ?[]const u8, env: ?[]const u8) ?[]const u8 {
    if (git) |g| if (valid(std.mem.trimEnd(u8, g, "\n"))) |d| return d;
    if (env) |e| if (valid(e)) |d| return d;
    return null;
}

/// `program -C dir log -1 --format=%ct`'s answer, or null when the program is missing, the
/// directory is no repository, or the answer is no date. The answer is `gpa`'s.
pub fn commitDateIn(
    gpa: std.mem.Allocator,
    io: Io,
    program: []const u8,
    dir: []const u8,
) ?[]const u8 {
    const res = std.process.run(gpa, io, .{
        .argv = &.{ program, "-C", dir, "log", "-1", "--format=%ct" },
        .stdout_limit = .limited(256),
        .stderr_limit = .limited(1 << 12),
    }) catch return null;
    gpa.free(res.stderr);
    if (!res.term.success() or choose(res.stdout, null) == null) {
        gpa.free(res.stdout);
        return null;
    }
    return res.stdout;
}

/// The date of PB-01 for the repository at `root`, in `arena`, or null without either.
pub fn resolve(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    root: []const u8,
    env: *const std.process.Environ.Map,
) !?[]const u8 {
    const git = commitDateIn(gpa, io, "git", root);
    defer if (git) |g| gpa.free(g);
    const d = choose(git, env.get("SOURCE_DATE_EPOCH")) orelse return null;
    return try arena.dupe(u8, d);
}

/// A copy of `env` with `SOURCE_DATE_EPOCH` set to `date`, for a child such as `dpkg-deb` or
/// `xorriso` that reads it (PB-01).
pub fn withDate(
    arena: std.mem.Allocator,
    env: *const std.process.Environ.Map,
    date: []const u8,
) !std.process.Environ.Map {
    var m = try env.clone(arena);
    try m.put("SOURCE_DATE_EPOCH", date);
    return m;
}

test {
    _ = @import("epoch_test.zig");
}
