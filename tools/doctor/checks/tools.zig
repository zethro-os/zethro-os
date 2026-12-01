// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Doctor checks of the developer set (05-shell-tools sec. 2 and 3): every tool of R-TOOL-02
//! present with the editor, git, mc and environment files in place; Zig the pinned version
//! behind its links (R-TOOL-03); the examples built and run (R-TOOL-04); a manual page and
//! `--help` for every Debian tool, the version option for the upstream extras (R-TOOL-05).
//!
//! Invariant: the examples are built in one private directory from `mktemp -d` (mode 0700),
//! removed before the check returns, whatever the build did (07-security sec. 5).

const std = @import("std");
const step = @import("../../setup/step.zig");
const Report = @import("../report.zig").Report;
const upstream = @import("../../upstream.zig");
const editors = @import("../../setup/steps/editors.zig");

/// A Debian tool: its program in `/usr/bin`, which is also its manual page's name, and the
/// option that prints its help.
const Tool = struct { name: []const u8, help: []const u8 = "--help" };

/// R-TOOL-02 with 05 sec. 3 and PK-14, PK-15. tmux has no help option; `-V` stands in.
pub const debian = blk: {
    const plain = [_][]const u8{
        "gcc", "make", "pkg-config", "gdb", "git", "python3", "pip3",   "nano",  "micro",
        "mc",  "htop", "tree",       "jq",  "rg",  "fdfind",  "batcat", "unzip", "rsync",
        "man",
    };
    var out: [plain.len + 1]Tool = undefined;
    for (plain, 0..) |n, i| out[i] = .{ .name = n };
    out[plain.len] = .{ .name = "tmux", .help = "-V" };
    break :blk out;
};

/// DV-03: the version option of each upstream extra; Lite XL has none and starts the editor.
fn versionArg(name: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, name, "zig")) return "version";
    if (std.mem.eql(u8, name, "starship")) return "--version";
    return null;
}

pub fn present(c: *step.Ctx, r: *Report) !void {
    const id = "R-TOOL-02";
    const before = r.count(.fail);
    for (debian) |t|
        try exists(c, r, id, try std.fmt.allocPrint(c.arena, "usr/bin/{s}", .{t.name}));
    for (c.upstream.archives) |a| {
        if (c.edition == .server and !a.wanted(.server)) continue;
        try exists(c, r, id, try std.fmt.allocPrint(c.arena, "usr/local/bin/{s}", .{a.program}));
    }
    const py = try c.run(&.{ "python3", "--version" });
    if (!py.ok or !std.mem.startsWith(u8, py.stdout, "Python 3.13."))
        try r.add(.fail, id, "python3 is not 3.13", .{});
    if (!(try c.run(&.{ "python3", "-I", "-m", "venv", "--help" })).ok)
        try r.add(.fail, id, "python3 -m venv fails", .{});
    for (editors.system ++ editors.skel ++ [_]step.Managed{editors.profile(c)}) |m|
        if (!try step.current(c, m)) try r.add(.fail, id, "/{s} differs from 05", .{m.path});
    if (r.count(.fail) == before) try r.add(.ok, id, "the developer set and its settings", .{});
}

fn exists(c: *step.Ctx, r: *Report, id: []const u8, rel: []const u8) !void {
    _ = c.root.statFile(c.io, rel, .{}) catch |err| switch (err) {
        error.FileNotFound => return r.add(.fail, id, "/{s} missing", .{rel}),
        else => return err,
    };
}

pub fn zig(c: *step.Ctx, r: *Report) !void {
    const id = "R-TOOL-03";
    const pin = upstream.find(c.upstream, "zig") orelse return r.add(.fail, id, "no Zig pin", .{});
    const out = try c.run(&.{ "/usr/local/bin/zig", "version" });
    if (!out.ok or !std.mem.eql(u8, std.mem.trimEnd(u8, out.stdout, "\n"), pin.version))
        return r.add(.fail, id, "zig version is not {s}", .{pin.version});
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const n = c.root.readLink(c.io, "opt/zig", &buf) catch |err| switch (err) {
        error.FileNotFound, error.NotLink => return r.add(.fail, id, "/opt/zig is no link", .{}),
        else => return err,
    };
    const want = try std.fmt.allocPrint(c.arena, "zig-{s}", .{pin.version});
    if (!std.mem.eql(u8, buf[0..n], want)) return r.add(.fail, id, "/opt/zig is not {s}", .{want});
    try r.add(.ok, id, "zig {s} under /opt/zig", .{pin.version});
}

/// R-TOOL-04, DV-01: `make run` on a private copy of the examples prints the three greetings.
pub fn examples(c: *step.Ctx, r: *Report) !void {
    const id = "R-TOOL-04";
    // D10.12: the build takes seconds on hardware, so only `zethro-doctor --full` runs it.
    if (!c.full) return r.add(.skip, id, "not run: give --full", .{});
    // /tmp is noexec (07 sec. 4); the examples run from /var/tmp (05 DV-01).
    const made = try c.must(&.{ "mktemp", "-d", "/var/tmp/zethro-doctor.XXXXXXXX" });
    const dir = std.mem.trimEnd(u8, made.stdout, "\n");
    const ours = std.mem.startsWith(u8, dir, "/var/tmp/zethro-doctor.");
    if (!ours or std.mem.indexOfAny(u8, dir["/var/tmp/".len..], "/ ") != null)
        return error.BadTempDir;
    defer _ = c.run(&.{ "rm", "-rf", "--", dir }) catch {};
    _ = try c.must(&.{ "cp", "-r", "/usr/share/zethro/examples/.", dir });
    const cache = try std.fmt.allocPrint(c.arena, "ZIG_GLOBAL_CACHE_DIR={s}/.zig-global", .{dir});
    // The upstream programs are in /usr/local/bin, outside the doctor's system path.
    const path = "PATH=/usr/local/bin:/usr/bin:/bin";
    const out = try c.run(&.{ "env", path, cache, "make", "-s", "-C", dir, "run" });
    if (!out.ok) return r.add(.fail, id, "the examples do not build", .{});
    for ([_][]const u8{ "Hello from C", "Hello from Python", "Hello from Zig" }) |g| {
        if (std.mem.indexOf(u8, out.stdout, g) == null) return r.add(.fail, id, "no \"{s}\"", .{g});
    }
    try r.add(.ok, id, "the examples build and run", .{});
}

/// 05 DV-03: the Zethro commands, each with its manual page and `--help`.
pub const zethro_commands = [_]Tool{
    .{ .name = "zethro" },        .{ .name = "zethro-doctor" },
    .{ .name = "zethro-setup" },  .{ .name = "zethro-update" },
    .{ .name = "zethro-verify" },
};

pub fn manuals(c: *step.Ctx, r: *Report) !void {
    const id = "R-TOOL-05";
    const before = r.count(.fail);
    for (debian ++ zethro_commands) |t| {
        if (!(try c.run(&.{ "man", "-w", t.name })).ok)
            try r.add(.fail, id, "no manual page {s}", .{t.name});
        if (!(try c.run(&.{ t.name, t.help })).ok)
            try r.add(.fail, id, "{s} {s} fails", .{ t.name, t.help });
    }
    for (c.upstream.archives) |a| {
        const arg = versionArg(a.program) orelse continue;
        const bin = try std.fmt.allocPrint(c.arena, "/usr/local/bin/{s}", .{a.program});
        if (!(try c.run(&.{ bin, arg })).ok)
            try r.add(.fail, id, "{s} {s} fails", .{ a.program, arg });
    }
    if (r.count(.fail) == before) try r.add(.ok, id, "manual pages and help", .{});
}

const testing = std.testing;
const fake = @import("../../setup/fake.zig");

const pins: upstream.Upstream = .{ .hosts = &.{"ziglang.org"}, .archives = &.{.{
    .name = "zig",
    .version = "0.17.0",
    .url_dir = "https://ziglang.org/download/0.17.0",
    .asset = "zig-x86_64-linux-0.17.0.tar.xz",
    .sha256 = "1cbe9df9f27e6b78d14ccbca43b6703a404ef79ef1c463de901d7f088d4e2026",
    .file = "zig-x86_64-linux-0.17.0.tar.xz",
    .path = "/opt/zig",
    .edition = .both,
    .strip = 1,
    .program = "zig",
}} };

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

/// A server with every tool, Zig behind its links, the settings in place.
fn finished(t: *fake.Root) !void {
    t.ctx.upstream = pins;
    for (debian) |tool|
        try t.write(try std.fmt.allocPrint(t.ctx.arena, "usr/bin/{s}", .{tool.name}), "");
    try t.write("usr/local/bin/zig", "");
    try t.write("opt/zig-0.17.0/zig", "");
    try t.ctx.root.symLink(t.ctx.io, "zig-0.17.0", "opt/zig", .{});
    for (editors.system ++ editors.skel ++ [_]step.Managed{editors.profile(&t.ctx)}) |m|
        try step.install(&t.ctx, m);
    try t.fake.answer("python3 --version", "Python 3.13.5\n");
    try t.fake.answer("/usr/local/bin/zig version", "0.17.0\n");
}

test "R-TOOL-05: the four Zethro commands, each with its manual and --help (05 DV-03)" {
    var names: [zethro_commands.len][]const u8 = undefined;
    for (zethro_commands, &names) |c, *n| n.* = c.name;
    try testing.expectEqualStrings("zethro", names[0]);
    try testing.expectEqualStrings("zethro-doctor", names[1]);
    try testing.expectEqualStrings("zethro-setup", names[2]);
    try testing.expectEqualStrings("zethro-update", names[3]);
    for (zethro_commands) |c| try testing.expectEqualStrings("--help", c.help);
}

test "R-TOOL-02, R-TOOL-03, R-TOOL-05 on a finished server" {
    var t = try fake.Root.init();
    defer t.deinit();
    try finished(t);
    var r = report(t);
    try present(&t.ctx, &r);
    try zig(&t.ctx, &r);
    try manuals(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqual(@as(usize, 3), r.count(.ok));
    try testing.expect(t.fake.called("tmux -V"));
    // Isolated: Python takes no module from the directory the doctor was started in.
    try testing.expect(t.fake.called("python3 -I -m venv --help"));
    try testing.expect(t.fake.called("man -w gcc"));
}

test "a missing tool, a changed setting, another Zig, a missing manual: each fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try finished(t);
    try t.ctx.root.deleteFile(t.ctx.io, "usr/bin/jq");
    try t.write("etc/gitconfig", "[init]\n");
    try t.fake.answer("/usr/local/bin/zig version", "0.16.0\n");
    try t.fake.refuse("man -w gdb", "No manual entry for gdb");
    var r = report(t);
    try present(&t.ctx, &r);
    try zig(&t.ctx, &r);
    try manuals(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 4), r.count(.fail));
    try testing.expectEqual(@as(usize, 0), r.count(.ok));
}

test "R-TOOL-04: without --full nothing is built, the line says how (D10.12)" {
    var t = try fake.Root.init();
    defer t.deinit();
    var r = report(t);
    try examples(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.skip));
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expect(r.has(.skip, "not run: give --full"));
    try testing.expectEqual(@as(usize, 0), t.fake.calls.items.len);
}

test "R-TOOL-04: built in a private directory, removed afterwards" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.full = true;
    try t.fake.answer("mktemp -d", "/var/tmp/zethro-doctor.AbCd1234\n");
    try t.fake.answer("env ", "Hello from C\nHello from Python\nHello from Zig\n");
    var r = report(t);
    try examples(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.ok));
    // Zig is in /usr/local/bin, which the doctor's fixed system path lacks (E, D04.1).
    try testing.expect(t.fake.called("env PATH=/usr/local/bin:/usr/bin:/bin "));
    const copy = "cp -r /usr/share/zethro/examples/. /var/tmp/zethro-doctor.AbCd1234";
    try testing.expect(t.fake.called(copy));
    try testing.expect(t.fake.called("rm -rf -- /var/tmp/zethro-doctor.AbCd1234"));
}

test "R-TOOL-04: a failed build fails, and the directory is still removed" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.full = true;
    try t.fake.answer("mktemp -d", "/var/tmp/zethro-doctor.AbCd1234\n");
    try t.fake.refuse("env ", "cc: not found");
    var r = report(t);
    try examples(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.fail));
    try testing.expect(t.fake.called("rm -rf -- /var/tmp/zethro-doctor.AbCd1234"));
}
