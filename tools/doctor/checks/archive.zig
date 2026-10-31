// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Doctor checks of the repository (08-pipeline RP-02): R-PIPE-04, `zethro-keyring`
//! installed with its key and the `zethro` source naming it; R-SEC-08, every source of apt
//! naming its key with `Signed-By`, none marked trusted.

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;
const files = @import("../../keyring.zig");

const signed_by = "Signed-By: /" ++ files.key_path;

/// R-PIPE-04: the package, its key and the source that names it.
pub fn keyring(c: *step.Ctx, r: *Report) !void {
    const id = "R-PIPE-04";
    const q = try c.run(&.{ "dpkg-query", "-W", "-f", "${Status} ${Version}", "zethro-keyring" });
    const installed = "install ok installed ";
    if (!q.ok or !std.mem.startsWith(u8, q.stdout, installed))
        return r.add(.fail, id, "zethro-keyring is not installed", .{});
    const version = std.mem.trim(u8, q.stdout[installed.len..], " \n");
    const key = try c.read(files.key_path) orelse "";
    if (key.len == 0) return r.add(.fail, id, "/{s} missing", .{files.key_path});
    const src = try c.read(files.sources_path) orelse "";
    if (std.mem.indexOf(u8, src, "Suites: zethro\n") == null or
        std.mem.indexOf(u8, src, signed_by ++ "\n") == null)
        return r.add(.fail, id, "/{s} does not name the zethro key", .{files.sources_path});
    try r.add(.ok, id, "zethro-keyring {s}: the zethro source and its key", .{version});
}

/// R-SEC-08: every stanza of a `.sources` file has `Signed-By`; no source is trusted.
pub fn signed(c: *step.Ctx, r: *Report) !void {
    const id = "R-SEC-08";
    const before = r.count(.fail);
    var count: usize = 0;
    const list = "etc/apt/sources.list";
    if (try c.read(list)) |text| try oneLine(r, list, text, &count);
    var dir = c.root.openDir(c.io, "etc/apt/sources.list.d", .{ .iterate = true }) catch |err|
        switch (err) {
            error.FileNotFound => null,
            else => return err,
        };
    if (dir) |*d| {
        defer d.close(c.io);
        var it = d.iterate();
        while (try it.next(c.io)) |e| {
            if (e.kind != .file) continue;
            const path = try std.fmt.allocPrint(c.arena, "etc/apt/sources.list.d/{s}", .{e.name});
            const text = try c.read(path) orelse continue;
            if (std.mem.endsWith(u8, e.name, ".sources")) try deb822(r, path, text, &count);
            if (std.mem.endsWith(u8, e.name, ".list")) try oneLine(r, path, text, &count);
        }
    }
    if (r.count(.fail) == before)
        try r.add(.ok, id, "{d} sources, each signed by its key", .{count});
}

/// The stanzas of a deb822 file: each with `Signed-By`, none with `Trusted`.
fn deb822(r: *Report, path: []const u8, text: []const u8, count: *usize) !void {
    var stanzas = std.mem.splitSequence(u8, text, "\n\n");
    while (stanzas.next()) |s| {
        var has_types = false;
        var has_key = false;
        var lines = std.mem.splitScalar(u8, s, '\n');
        while (lines.next()) |line| {
            if (line.len == 0 or line[0] == '#') continue;
            if (std.mem.startsWith(u8, line, "Types:")) has_types = true;
            if (std.mem.startsWith(u8, line, "Signed-By:")) has_key = true;
            if (std.ascii.startsWithIgnoreCase(line, "trusted:"))
                try r.add(.fail, "R-SEC-08", "/{s}: a source marked trusted", .{path});
        }
        if (!has_types) continue;
        count.* += 1;
        if (!has_key) try r.add(.fail, "R-SEC-08", "/{s}: a source without Signed-By", .{path});
    }
}

/// The lines of a one-line list: each `deb` line with `signed-by`, none with `trusted`.
fn oneLine(r: *Report, path: []const u8, text: []const u8, count: *usize) !void {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (!std.mem.startsWith(u8, line, "deb")) continue;
        count.* += 1;
        if (std.ascii.findIgnoreCase(line, "trusted=") != null) {
            try r.add(.fail, "R-SEC-08", "/{s}: a source marked trusted", .{path});
        } else if (std.mem.indexOf(u8, line, "signed-by=") == null)
            try r.add(.fail, "R-SEC-08", "/{s}: a source without signed-by", .{path});
    }
}

test {
    _ = @import("archive_test.zig");
}
