// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Test support of `zethro-setup` (STANDARD ZT-06): a fake root directory, a fake command
//! boundary that records every argument vector and answers from rules, and the captured log.
//! Imported by test blocks only; nothing here reaches the tool.

const std = @import("std");
const Io = std.Io;
const step = @import("step.zig");

const testing = std.testing;

/// What a command leaves behind, as `tar` or `curl` would: a file below the root.
pub const Creates = struct { path: []const u8, data: []const u8 };

/// Answers a command whose joined argument vector starts with `prefix`; the last rule added
/// wins. Unmatched commands succeed with no output.
pub const Fake = struct {
    arena: std.mem.Allocator,
    dir: Io.Dir,
    rules: std.ArrayList(struct {
        prefix: []const u8,
        out: step.Output,
        creates: ?Creates,
    }) = .empty,
    calls: std.ArrayList([]const u8) = .empty,

    pub fn on(f: *Fake, prefix: []const u8, out: step.Output) !void {
        try f.rules.append(f.arena, .{ .prefix = prefix, .out = out, .creates = null });
    }

    /// A command that succeeds with `stdout`.
    pub fn answer(f: *Fake, prefix: []const u8, stdout: []const u8) !void {
        try f.on(prefix, .{ .ok = true, .stdout = stdout, .stderr = "" });
    }

    /// A command that fails with `stderr`.
    pub fn refuse(f: *Fake, prefix: []const u8, stderr: []const u8) !void {
        try f.on(prefix, .{ .ok = false, .stdout = "", .stderr = stderr });
    }

    /// As `on`, and the answer writes `creates` below the root.
    pub fn onCreating(f: *Fake, prefix: []const u8, out: step.Output, creates: Creates) !void {
        try f.rules.append(f.arena, .{ .prefix = prefix, .out = out, .creates = creates });
    }

    /// True when a recorded call starts with `prefix`.
    pub fn called(f: *const Fake, prefix: []const u8) bool {
        for (f.calls.items) |c| if (std.mem.startsWith(u8, c, prefix)) return true;
        return false;
    }

    fn run(
        ptr: *anyopaque,
        arena: std.mem.Allocator,
        argv: []const []const u8,
    ) anyerror!step.Output {
        const f: *Fake = @ptrCast(@alignCast(ptr));
        const joined = try std.mem.join(f.arena, " ", argv);
        try f.calls.append(f.arena, joined);
        var i = f.rules.items.len;
        while (i > 0) {
            i -= 1;
            const r = f.rules.items[i];
            if (!std.mem.startsWith(u8, joined, r.prefix)) continue;
            if (r.creates) |c| {
                if (std.fs.path.dirname(c.path)) |d| try f.dir.createDirPath(testing.io, d);
                try f.dir.writeFile(testing.io, .{ .sub_path = c.path, .data = c.data });
            }
            return .{
                .ok = r.out.ok,
                .code = r.out.code,
                .stdout = try arena.dupe(u8, r.out.stdout),
                .stderr = try arena.dupe(u8, r.out.stderr),
            };
        }
        return .{ .ok = true, .stdout = "", .stderr = "" };
    }
};

/// A temporary root with a context over it. Heap-allocated so the context's pointers into it
/// stay valid; `deinit` frees everything.
pub const Root = struct {
    tmp: testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    fake: Fake,
    log: Io.Writer.Allocating,
    ctx: step.Ctx,

    pub fn init() !*Root {
        const t = try testing.allocator.create(Root);
        errdefer testing.allocator.destroy(t);
        t.tmp = testing.tmpDir(.{});
        t.arena = .init(testing.allocator);
        const a = t.arena.allocator();
        t.fake = .{ .arena = a, .dir = t.tmp.dir };
        t.log = .init(a);
        t.ctx = .{
            .arena = a,
            .io = testing.io,
            .root = t.tmp.dir,
            .root_path = try t.tmp.dir.realPathFileAlloc(testing.io, ".", a),
            .sys = .{ .ptr = &t.fake, .runFn = Fake.run },
            .log = &t.log.writer,
            .edition = .server,
            .firmware = .bios,
        };
        return t;
    }

    pub fn deinit(t: *Root) void {
        t.tmp.cleanup();
        t.arena.deinit();
        testing.allocator.destroy(t);
    }

    /// Writes `rel` below the root, creating its directories.
    pub fn write(t: *Root, rel: []const u8, data: []const u8) !void {
        if (std.fs.path.dirname(rel)) |dir| try t.tmp.dir.createDirPath(testing.io, dir);
        try t.tmp.dir.writeFile(testing.io, .{ .sub_path = rel, .data = data });
    }

    pub fn logged(t: *Root) []const u8 {
        return t.log.written();
    }
};
