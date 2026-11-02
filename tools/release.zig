// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `release` (08-pipeline sec. 6): `point`, the point release of RL-01 to RL-03; `check`,
//! the tag of RL-04; `stage`, the staged release of RL-05; `request`, the signing request of
//! RL-06 and RL-11; `adopt`, the signatures taken in, RL-12; `publish`, RL-07; `verify`, the
//! user's view of RL-08. Each subcommand prints one success line last.

const std = @import("std");
const Io = std.Io;
const point_run = @import("point_run.zig");
const stage = @import("stage.zig");
const publish = @import("publish.zig");
const verify = @import("verify.zig");
const sign_run = @import("sign_run.zig");

const usage =
    \\usage: release point --root DIR --cache DIR --user NAME [--commit yes|no] [--push yes|no]
    \\       release check --root DIR --version X.Y.Z
    \\       release stage --version X.Y.Z --key FILE --repo DIR --server ISO --desktop ISO
    \\                     --out DIR
    \\       release request --root DIR --stage DIR --handover DIR --version X.Y.Z
    \\                       --fingerprint FPR
    \\       release adopt --stage DIR --signed DIR --version X.Y.Z --fingerprint FPR --work DIR
    \\       release publish --from DIR --to DIR
    \\       release verify --url URL --version X.Y.Z --work DIR --user NAME --verifier EXE
    \\                      --pin FPR [--site DIR]
    \\
;

const Sub = enum { point, check, stage, request, adopt, publish, verify };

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
        .request => sign_run.requestCommand(c, argv[2..]),
        .adopt => sign_run.adoptCommand(c, argv[2..]),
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
    _ = @import("sign.zig");
    _ = @import("publish.zig");
    _ = @import("verify.zig");
}
