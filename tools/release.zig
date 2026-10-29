// SPDX-License-Identifier: BSD-2-Clause
//! `release` (08-pipeline sec. 6): `point`, the point release of RL-01 to RL-03; `check`,
//! the tag of RL-04; `stage`, the staged release of RL-05 and RL-06; `publish`, RL-07;
//! `verify`, the user's view of RL-08. Each subcommand prints one success line last.

const std = @import("std");
const Io = std.Io;
const point_run = @import("point_run.zig");
const stage = @import("stage.zig");
const publish = @import("publish.zig");
const verify = @import("verify.zig");

const usage =
    \\usage: release point --root DIR --cache DIR --user NAME [--commit yes|no] [--push yes|no]
    \\       release check --root DIR --version X.Y.Z
    \\       release stage --version X.Y.Z --key-dir DIR --repo DIR --server ISO --desktop ISO
    \\                     --out DIR
    \\       release publish --from DIR --to DIR
    \\       release verify --url URL --version X.Y.Z --work DIR --user NAME [--site DIR]
    \\
;

const Sub = enum { point, check, stage, publish, verify };

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [4096]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    const sub = if (argv.len > 1) std.meta.stringToEnum(Sub, argv[1]) else null;
    const c = point_run.ctx(init.gpa, arena, init.io, w);
    const result = if (sub) |s| switch (s) {
        .point => point_run.command(c, argv[2..]),
        .check => stage.check(c, argv[2..]),
        .stage => stage.command(c, argv[2..]),
        .publish => publish.command(c, argv[2..]),
        .verify => verify.command(c, argv[2..]),
    } else error.Usage;
    result catch |err| {
        try w.print("release: failed: {t}\n{s}", .{ err, usage });
        try w.flush();
        return 1;
    };
    try w.flush();
    return 0;
}

test {
    _ = @import("point.zig");
    _ = @import("stage.zig");
    _ = @import("publish.zig");
    _ = @import("verify.zig");
}
