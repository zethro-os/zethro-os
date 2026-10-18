// SPDX-License-Identifier: BSD-2-Clause
//! The step framework of `zethro-setup` (03-installer sec. 3): the context every step gets,
//! the command boundary, and managed files (ST-01 to ST-03, ST-09).
//!
//! Invariants: every path a step names is relative to `Ctx.root`, so a test runs a step
//! against a fake root directory (HACKING ZT-06); commands run by argument vector through
//! `Sys` and are logged with control bytes escaped (SC-04, SC-05); a managed file reaches
//! its place only by rename after its consumer accepted it (ST-02, SC-08); nothing secret is
//! passed to a command or logged (ST-06).

const std = @import("std");
const Io = std.Io;

pub const Edition = enum { server, desktop };
pub const Firmware = enum { uefi, bios };

pub const max_file = 1 << 20;

/// What a command did. Strings live in the arena of the call.
pub const Output = struct { ok: bool, stdout: []const u8, stderr: []const u8 };

/// The command boundary (STYLE B12, B15): the system's processes, or the fake of the tests.
pub const Sys = struct {
    ptr: *anyopaque,
    runFn: *const fn (
        ptr: *anyopaque,
        arena: std.mem.Allocator,
        argv: []const []const u8,
    ) anyerror!Output,

    pub fn run(s: Sys, arena: std.mem.Allocator, argv: []const []const u8) !Output {
        return s.runFn(s.ptr, arena, argv);
    }
};

/// What every step reads and uses. `root` is `/` on a system and a temporary directory in a
/// test; `root_path` is its absolute path, for commands that take a path.
pub const Ctx = struct {
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    root_path: []const u8,
    sys: Sys,
    log: *Io.Writer,
    /// From the edition file once the step `check` has read it.
    edition: Edition,
    firmware: Firmware,
    /// The edition given with `--edition` (ST-08), for a system without an edition file.
    requested: ?Edition = null,

    /// The absolute path of `rel` below the root.
    pub fn abs(c: *Ctx, rel: []const u8) ![]const u8 {
        _ = c;
        _ = rel;
        return error.NotImplemented;
    }

    /// The content of `rel`, or null when it does not exist.
    pub fn read(c: *Ctx, rel: []const u8) !?[]const u8 {
        _ = c;
        _ = rel;
        return error.NotImplemented;
    }

    /// Runs `argv`, logging the command and its output escaped (SC-04).
    pub fn run(c: *Ctx, argv: []const []const u8) !Output {
        _ = c;
        _ = argv;
        return error.NotImplemented;
    }

    /// As `run`; a failed command is `error.CommandFailed`.
    pub fn must(c: *Ctx, argv: []const []const u8) !Output {
        _ = c;
        _ = argv;
        return error.NotImplemented;
    }
};

/// One step of the table of 03 sec. 3: `apply` runs only when `check` is false (ST-01).
pub const Step = struct {
    name: []const u8,
    check: *const fn (c: *Ctx) anyerror!bool,
    apply: *const fn (c: *Ctx) anyerror!void,
};

/// The argument vector that validates a candidate file at an absolute path (ST-02).
pub const Validator = *const fn (c: *Ctx, candidate: []const u8) anyerror![]const []const u8;

/// A file `zethro-setup` owns (ST-03, ST-09).
pub const Managed = struct {
    /// Relative to the root, e.g. `etc/ssh/sshd_config.d/10-zethro.conf`.
    path: []const u8,
    rule: []const u8,
    body: []const u8,
    mode: std.posix.mode_t = 0o644,
    /// Null for a file with no validator; a unit test parses it instead (CF-02).
    validate: ?Validator = null,
};

/// The managed-file header of ST-03, naming the local file of the same name.
pub fn header(w: *Io.Writer, m: Managed) Io.Writer.Error!void {
    _ = w;
    _ = m;
}

/// The full text of `m`: header, then body.
pub fn text(arena: std.mem.Allocator, m: Managed) ![]const u8 {
    _ = arena;
    _ = m;
    return error.NotImplemented;
}

/// A repository file without its SPDX line, which belongs to the repository, not the system.
pub fn body(comptime file: []const u8) []const u8 {
    _ = file;
    return "";
}

/// True when `m` is in place with its text and mode.
pub fn current(c: *Ctx, m: Managed) !bool {
    _ = c;
    _ = m;
    return error.NotImplemented;
}

/// Writes `m` beside its target, syncs, validates, renames (ST-02). A rejected candidate is
/// removed and `error.Invalid` returned; the previous file stays.
pub fn install(c: *Ctx, m: Managed) !void {
    _ = c;
    _ = m;
    return error.NotImplemented;
}

/// The local file of ST-03: `etc/zethro/local/<name>`, placed beside the managed file as
/// `90-local-<name>` (ST-09) and validated as the managed one is.
pub const Local = struct {
    name: []const u8,
    /// Directory of the target, relative to the root.
    dir: []const u8,
    validate: ?Validator = null,
};

/// True when the target equals the local file, or both are absent.
pub fn localCurrent(c: *Ctx, l: Local) !bool {
    _ = c;
    _ = l;
    return error.NotImplemented;
}

/// Copies the local file into place, validated; removes the target when the local file is
/// gone. The local file itself is never touched.
pub fn localInstall(c: *Ctx, l: Local) !void {
    _ = c;
    _ = l;
    return error.NotImplemented;
}

const testing = std.testing;
const fake = @import("fake.zig");

test "header names the rule and the local file" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const m: Managed = .{
        .path = "etc/ssh/sshd_config.d/10-zethro.conf",
        .rule = "SS-01",
        .body = "",
    };
    try header(&out.writer, m);
    try testing.expectEqualStrings(
        "# Managed by zethro-setup; rule SS-01; edit /etc/zethro/local/10-zethro.conf instead\n",
        out.written(),
    );
}

test "body drops the SPDX line only" {
    try testing.expectEqualStrings(
        "# rule\nkey value\n",
        body("# SPDX-License-Identifier: BSD-2-Clause\n# rule\nkey value\n"),
    );
}

test "install writes text and mode; current sees it; a second install is unchanged" {
    var t = try fake.Root.init();
    defer t.deinit();
    const m: Managed = .{
        .path = "etc/x.d/50-zethro-x",
        .rule = "PK-03",
        .body = "a 1\n",
        .mode = 0o600,
    };
    try testing.expect(!try current(&t.ctx, m));
    try install(&t.ctx, m);
    try testing.expect(try current(&t.ctx, m));
    const got = (try t.ctx.read("etc/x.d/50-zethro-x")).?;
    try testing.expect(std.mem.endsWith(u8, got, "instead\na 1\n"));
    const st = try t.ctx.root.statFile(t.ctx.io, "etc/x.d/50-zethro-x", .{});
    try testing.expectEqual(@as(std.posix.mode_t, 0o600), st.permissions.toMode() & 0o777);
}

fn validatorArgv(c: *Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "validate", candidate });
}

test "install validates the candidate beside the target before it takes effect" {
    var t = try fake.Root.init();
    defer t.deinit();
    const m: Managed = .{
        .path = "etc/a/f.conf",
        .rule = "SS-01",
        .body = "new\n",
        .validate = validatorArgv,
    };
    try install(&t.ctx, m);
    const call = t.fake.calls.items[0];
    try testing.expect(std.mem.startsWith(u8, call, "validate "));
    try testing.expect(std.mem.indexOf(u8, call, "/etc/a/") != null);
    try testing.expect(std.mem.indexOf(u8, call, "/etc/a/f.conf") == null);
}

test "a rejected candidate leaves the old file and no temporary file" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.write("etc/a/f.conf", "old\n");
    try t.fake.on("validate", .{ .ok = false, .stdout = "", .stderr = "line 3: bad\n" });
    const m: Managed = .{
        .path = "etc/a/f.conf",
        .rule = "SS-01",
        .body = "new\n",
        .validate = validatorArgv,
    };
    try testing.expectError(error.Invalid, install(&t.ctx, m));
    try testing.expectEqualStrings("old\n", (try t.ctx.read("etc/a/f.conf")).?);
    var dir = try t.ctx.root.openDir(t.ctx.io, "etc/a", .{ .iterate = true });
    defer dir.close(t.ctx.io);
    var it = dir.iterate();
    var n: usize = 0;
    while (try it.next(t.ctx.io)) |_| n += 1;
    try testing.expectEqual(@as(usize, 1), n);
}

test "read: null for a missing file" {
    var t = try fake.Root.init();
    defer t.deinit();
    try testing.expect(try t.ctx.read("etc/none") == null);
}

test "run logs the command and escapes control bytes of its output" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.on("echo", .{ .ok = true, .stdout = "a\x1b[0mb\n", .stderr = "" });
    _ = try t.ctx.run(&.{ "echo", "x" });
    const log = t.logged();
    try testing.expect(std.mem.indexOf(u8, log, "$ echo x\n") != null);
    try testing.expect(std.mem.indexOf(u8, log, "a\\x1b[0mb\n") != null);
    try testing.expectError(error.CommandFailed, blk: {
        try t.fake.on("false", .{ .ok = false, .stdout = "", .stderr = "" });
        break :blk t.ctx.must(&.{"false"});
    });
}

test "local file: copied beside the managed one, removed when gone, never touched" {
    var t = try fake.Root.init();
    defer t.deinit();
    const l: Local = .{ .name = "zethro.yaml", .dir = "etc/netplan" };
    try testing.expect(try localCurrent(&t.ctx, l));
    try t.write("etc/zethro/local/zethro.yaml", "network: {}\n");
    try testing.expect(!try localCurrent(&t.ctx, l));
    try localInstall(&t.ctx, l);
    const copy = (try t.ctx.read("etc/netplan/90-local-zethro.yaml")).?;
    try testing.expectEqualStrings("network: {}\n", copy);
    try testing.expect(try localCurrent(&t.ctx, l));
    try t.ctx.root.deleteFile(t.ctx.io, "etc/zethro/local/zethro.yaml");
    try localInstall(&t.ctx, l);
    try testing.expect(try t.ctx.read("etc/netplan/90-local-zethro.yaml") == null);
}
