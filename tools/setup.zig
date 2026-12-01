// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `zethro-setup`, stage 2 of 03-installer sec. 3 (D-05, R-INST-02 to R-INST-04): runs the
//! steps in the order of the chapter's table, each `apply` only where its `check` is false
//! (ST-01), reports one line per step on standard output for the console, and writes the
//! commands and their output to `/var/log/zethro-setup.log`. When every step passed, it
//! writes `/var/lib/zethro/setup.done`, which ends the first-boot unit's runs (ST-08).
//!
//! Options: `--edition server|desktop`, for a system without an edition file (ST-08). There
//! is no option that skips or weakens a step (ST-04).
//!
//! Invariants: a step's `check` is asked again after its `apply`, so a step that does not
//! settle fails instead of reporting success; a failing step is reported and the run goes
//! on, the firewall and the hardening before the network, so a failed network step never
//! leaves a host unhardened (ST-17); `check` alone stops the run; after a failure the run
//! ends with the list of failed steps and no marker is written.

const std = @import("std");
const Io = std.Io;
const step = @import("setup/step.zig");
const args = @import("args.zig");
const upstream = @import("upstream.zig");

pub const log_path = "var/log/zethro-setup.log";
pub const marker = "var/lib/zethro/setup.done";

/// The steps of 03 sec. 3 in the order of ST-17: `grub` follows `apt` (ST-08), `security`,
/// the firewall, updates and hardening of step 6, comes before `network`; `ssh` is the SSH
/// part of step 5.
pub const steps = [_]step.Step{
    @import("setup/steps/check.zig").step_def,
    @import("setup/steps/apt.zig").step_def,
    @import("setup/steps/grub.zig").step_def,
    @import("setup/steps/upstream.zig").step_def,
    @import("setup/steps/shell.zig").step_def,
    @import("setup/steps/security.zig").step_def,
    @import("setup/steps/network.zig").step_def,
    @import("setup/steps/ssh.zig").step_def,
    @import("setup/steps/options.zig").step_def,
    @import("setup/steps/desktop.zig").step_def,
    @import("setup/steps/examples.zig").step_def,
};

pub const Options = struct { edition: ?step.Edition = null, help: bool = false };

const usage = "usage: zethro-setup [--edition server|desktop | --help]\n";

/// Parses the arguments after the program name; `--help` alone asks for the usage.
pub fn parseArgs(argv: []const []const u8) args.Error!Options {
    if (argv.len == 1 and std.mem.eql(u8, argv[0], "--help")) return .{ .help = true };
    const raw = try args.pairs(enum { edition }, argv);
    const edition = raw.get(.edition) orelse return .{};
    return .{ .edition = try args.oneOf(step.Edition, edition) };
}

/// What a run did.
pub const Summary = struct { applied: usize };

/// Runs `list` over `c`, one report line per step on `out`. A failed step is reported and
/// the next runs, but after `check`; then `error.StepsFailed` after the list (ST-17).
pub fn runSteps(c: *step.Ctx, list: []const step.Step, out: *Io.Writer) !Summary {
    var applied: usize = 0;
    var failed: std.ArrayList([]const u8) = .empty;
    for (list) |s| {
        try c.log.print("== {s}\n", .{s.name});
        const changed = runOne(c, s) catch |err| {
            try c.log.print("== {s}: {t}\n", .{ s.name, err });
            try c.log.flush();
            try out.print("zethro-setup: {s}: FAIL {t}\n", .{ s.name, err });
            try out.flush();
            try failed.append(c.arena, s.name);
            if (std.mem.eql(u8, s.name, "check")) break;
            continue;
        };
        if (changed) applied += 1;
        const what = if (changed) "applied" else "no change";
        try out.print("zethro-setup: {s}: {s}\n", .{ s.name, what });
        try out.flush();
    }
    if (failed.items.len == 0) return .{ .applied = applied };
    try out.writeAll("zethro-setup: failed: ");
    for (failed.items, 0..) |n, i| try out.print("{s}{s}", .{ if (i > 0) ", " else "", n });
    try out.writeAll("\n");
    try out.flush();
    return error.StepsFailed;
}

/// ST-01: `apply` only when `check` is false, and `check` must hold after it.
fn runOne(c: *step.Ctx, s: step.Step) !bool {
    if (try s.check(c)) return false;
    try s.apply(c);
    if (!try s.check(c)) return error.NotSettled;
    return true;
}

/// The last report line and the marker of a run that passed.
pub fn finish(c: *step.Ctx, s: Summary, out: *Io.Writer) !void {
    try step.writeAtomic(c, marker, "", 0o644, null);
    // ST-21: what the steps wrote on disk, for a reset or a power loss right after the run.
    if (s.applied > 0) _ = try c.must(&.{"sync"});
    if (s.applied == 0) {
        try out.writeAll("zethro-setup: no change\n");
    } else try out.print(
        "zethro-setup: done, {d} step{s} applied\n",
        .{ s.applied, if (s.applied == 1) "" else "s" },
    );
    try out.flush();
}

/// The system's processes, with a fixed environment: the system path, `C.UTF-8` for
/// services (02-base sec. 1), apt without a terminal, and no service restarts by
/// needrestart while stage 2 installs (the reboot after stage 2 restarts them).
const System = struct {
    gpa: std.mem.Allocator,
    io: Io,
    env: *const std.process.Environ.Map,

    fn run(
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
            .stdout = try arena.dupe(u8, res.stdout),
            .stderr = try arena.dupe(u8, res.stderr),
        };
    }
};

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const arena = init.arena.allocator();
    var out_buf: [1024]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), io, &out_buf);
    const out = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    const o = parseArgs(argv[1..]) catch |err| {
        try out.print("zethro-setup: {t}\n{s}", .{ err, usage });
        try out.flush();
        return 2;
    };
    if (o.help) {
        try out.writeAll(usage);
        try out.flush();
        return 0;
    }
    if (std.os.linux.geteuid() != 0) {
        try args.notRoot(out, "zethro-setup");
        try out.flush();
        return 3;
    }
    var root = try Io.Dir.cwd().openDir(io, "/", .{});
    defer root.close(io);
    try root.createDirPath(io, std.fs.path.dirname(log_path).?);
    const log_file = try root.createFile(io, log_path, .{ .truncate = false });
    defer log_file.close(io);
    try log_file.setPermissions(io, .fromMode(0o640));
    var log_buf: [4096]u8 = undefined;
    var log: Io.File.Writer = log_file.writer(io, &log_buf);
    try log.seekTo((try log_file.stat(io)).size);

    var env: std.process.Environ.Map = .init(arena);
    try env.put("PATH", "/usr/sbin:/usr/bin:/sbin:/bin");
    try env.put("LANG", "C.UTF-8");
    try env.put("DEBIAN_FRONTEND", "noninteractive");
    try env.put("NEEDRESTART_SUSPEND", "1");
    var system: System = .{ .gpa = init.gpa, .io = io, .env = &env };
    const efi = if (root.access(io, "sys/firmware/efi", .{})) true else |_| false;
    var c: step.Ctx = .{
        .arena = arena,
        .io = io,
        .root = root,
        .root_path = "/",
        .sys = .{ .ptr = &system, .runFn = System.run },
        .log = &log.interface,
        .edition = .server,
        .firmware = if (efi) .uefi else .bios,
        .requested = o.edition,
        .upstream = try upstream.parse(init.gpa, arena, @embedFile("conf_upstream")),
    };
    const summary = runSteps(&c, &steps, out) catch return 1;
    try finish(&c, summary, out);
    try log.interface.flush();
    return 0;
}

const testing = std.testing;
const fake = @import("setup/fake.zig");

test {
    _ = @import("setup/step.zig");
    _ = @import("setup/interfaces.zig");
    _ = @import("setup/steps/check.zig");
    _ = @import("setup/steps/apt.zig");
    _ = @import("setup/steps/grub.zig");
    _ = @import("setup/steps/network.zig");
    _ = @import("setup/steps/ssh.zig");
    _ = @import("setup/steps/shell.zig");
    _ = @import("setup/steps/upstream.zig");
    _ = @import("setup/steps/editors.zig");
    _ = @import("setup/steps/examples.zig");
    _ = @import("setup/steps/hardening.zig");
    _ = @import("setup/steps/options.zig");
    _ = @import("setup/choices.zig");
    _ = @import("setup/steps/mounts.zig");
    _ = @import("setup/steps/security.zig");
    _ = @import("setup/steps/printing_test.zig");
    _ = @import("setup/steps/desktop.zig");
    _ = @import("setup/users.zig");
    _ = @import("upstream.zig");
    _ = @import("poollock.zig");
    _ = @import("setup_run_test.zig");
    _ = @import("setup/identity.zig");
    _ = @import("setup/efi.zig");
    _ = @import("setup/steps/grub_identity.zig");
}

test "steps in the order of 03 ST-17: security before network, examples last" {
    // ST-16: the security options after the baseline they add to.
    // ST-17: the firewall and the hardening before the network.
    const want = [_][]const u8{
        "check",   "apt", "grub",    "upstream", "shell",    "security",
        "network", "ssh", "options", "desktop",  "examples",
    };
    try testing.expectEqual(want.len, steps.len);
    for (want, 0..) |w, i| try testing.expectEqualStrings(w, steps[i].name);
}

test "the compiled pin: Starship 1.27.0, the current release at pin time (02-base UP-02)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const u = try upstream.parse(testing.allocator, a.allocator(), @embedFile("conf_upstream"));
    const s = upstream.find(u, "starship").?;
    try testing.expectEqualStrings("1.27.0", s.version);
    const sum = "10c8eb4cb3b761d9bf59ea828444c2dab36c900b7d69a69e08814b286969df89";
    try testing.expectEqualStrings(sum, s.sha256);
}

test "parseArgs: no option, or one edition; nothing else" {
    try testing.expect((try parseArgs(&.{})).edition == null);
    const o = try parseArgs(&.{ "--edition", "server" });
    try testing.expectEqual(step.Edition.server, o.edition.?);
    try testing.expectError(error.BadValue, parseArgs(&.{ "--edition", "laptop" }));
    try testing.expectError(error.MissingValue, parseArgs(&.{"--edition"}));
    try testing.expectError(error.UnknownOption, parseArgs(&.{"--skip-security"}));
    const twice = [_][]const u8{ "--edition", "server", "--edition", "server" };
    try testing.expectError(error.Repeated, parseArgs(&twice));
    // 05 DV-03: --help, as any user.
    try testing.expect((try parseArgs(&.{"--help"})).help);
}

var applied_flag = false;
fn alwaysDone(_: *step.Ctx) anyerror!bool {
    return true;
}
fn doneAfterApply(_: *step.Ctx) anyerror!bool {
    return applied_flag;
}
fn setFlag(_: *step.Ctx) anyerror!void {
    applied_flag = true;
}
fn never(_: *step.Ctx) anyerror!bool {
    return false;
}
fn nothing(_: *step.Ctx) anyerror!void {}
fn broken(_: *step.Ctx) anyerror!void {
    return error.Broken;
}

test "a finished system: every step reports no change, and so does the run" {
    var t = try fake.Root.init();
    defer t.deinit();
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const s = try runSteps(&t.ctx, &.{
        .{ .name = "one", .check = alwaysDone, .apply = nothing },
        .{ .name = "two", .check = alwaysDone, .apply = nothing },
    }, &out.writer);
    try finish(&t.ctx, s, &out.writer);
    try testing.expectEqualStrings(
        "zethro-setup: one: no change\nzethro-setup: two: no change\nzethro-setup: no change\n",
        out.written(),
    );
    try testing.expect(try t.ctx.read(marker) != null);
}

test "a step applies once and is checked again" {
    var t = try fake.Root.init();
    defer t.deinit();
    applied_flag = false;
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const one: step.Step = .{ .name = "one", .check = doneAfterApply, .apply = setFlag };
    const s = try runSteps(&t.ctx, &.{one}, &out.writer);
    try finish(&t.ctx, s, &out.writer);
    try testing.expectEqualStrings(
        "zethro-setup: one: applied\nzethro-setup: done, 1 step applied\n",
        out.written(),
    );
}

test "a step that does not settle, or fails, is reported; the run fails without the marker" {
    var t = try fake.Root.init();
    defer t.deinit();
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try testing.expectError(error.StepsFailed, runSteps(&t.ctx, &.{
        .{ .name = "one", .check = never, .apply = nothing },
        .{ .name = "two", .check = alwaysDone, .apply = nothing },
    }, &out.writer));
    try testing.expectError(error.StepsFailed, runSteps(&t.ctx, &.{
        .{ .name = "three", .check = never, .apply = broken },
    }, &out.writer));
    // ST-17: the step after a failed one runs.
    try testing.expectEqualStrings("zethro-setup: one: FAIL NotSettled\n" ++
        "zethro-setup: two: no change\nzethro-setup: failed: one\n" ++
        "zethro-setup: three: FAIL Broken\nzethro-setup: failed: three\n", out.written());
    try testing.expect(try t.ctx.read(marker) == null);
}

test "ST-21: a run that applied a step syncs, a run that changed nothing does not" {
    var t = try fake.Root.init();
    defer t.deinit();
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try finish(&t.ctx, .{ .applied = 0 }, &out.writer);
    try testing.expect(!t.fake.called("sync"));
    try finish(&t.ctx, .{ .applied = 2 }, &out.writer);
    try testing.expect(t.fake.called("sync"));
}
