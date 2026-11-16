// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `zethro-doctor` (09-testing sec. 5, R-BASE-06): runs the check of every runtime entry of
//! the coverage table on the running system and prints one line per result, then a summary.
//! Exit status 1 on any failure, 2 on warnings only, 3 when it cannot run.
//!
//! The doctor reads system state and writes nothing (07-security sec. 5); it runs as root,
//! since the loaded ruleset and sshd's effective configuration are root-only.
//!
//! Invariants: every runtime entry of the table has exactly one check and every check one
//! entry, asserted at compile time; checks run in table order.

const std = @import("std");
const Io = std.Io;
const why = @import("why.zig");
const step = @import("setup/step.zig");
const table = @import("doctor/table.zig");
const report = @import("doctor/report.zig");
const upstream = @import("upstream.zig");
const boot_checks = @import("doctor/checks/boot.zig");
const base = @import("doctor/checks/base.zig");
const identity = @import("doctor/checks/identity.zig");
const network = @import("doctor/checks/network.zig");
const shell = @import("doctor/checks/shell.zig");
const tools = @import("doctor/checks/tools.zig");
const hardening = @import("doctor/checks/hardening.zig");
const printing = @import("doctor/checks/printing.zig");
const notice = @import("doctor/notice.zig");
const security = @import("doctor/checks/security.zig");
const resources = @import("doctor/checks/resources.zig");
const archive = @import("doctor/checks/archive.zig");
const options = @import("doctor/checks/options.zig");
const core = @import("doctor/checks/core.zig");
const sec_step = @import("setup/steps/security.zig");

/// What a run does: the checks, or, inside the empty network namespace the firewall check
/// starts it in, load the managed ruleset and list it (07-security FW-03).
pub const Mode = enum { checks, full, list_managed_ruleset, reboot_notice, help };

const usage = "usage: zethro-doctor [--full | --reboot-notice | --help]\n";

pub fn mode(args: []const []const u8) ?Mode {
    if (args.len == 0) return .checks;
    // 09 sec. 5, D10.12: the checks that build the examples too.
    if (args.len == 1 and std.mem.eql(u8, args[0], "--full")) return .full;
    if (args.len == 1 and std.mem.eql(u8, args[0], "--list-managed-ruleset"))
        return .list_managed_ruleset;
    // 07-security sec. 3: the top bar's reboot notice, for any user.
    if (args.len == 1 and std.mem.eql(u8, args[0], "--reboot-notice")) return .reboot_notice;
    // 05 DV-03: the usage, for any user.
    if (args.len == 1 and std.mem.eql(u8, args[0], "--help")) return .help;
    return null;
}

/// FW-03, run by the firewall check inside an empty network namespace: loads
/// `/etc/nftables.d/zethro.nft` with its local files, then lists the result, in two runs of `nft`,
/// since a listing inside the loading batch lacks the rules (V, nftables 1.1.3).
fn listManagedRuleset(c: *step.Ctx, out: *Io.Writer) !u8 {
    const load = try c.run(&.{ "nft", "-f", "/" ++ sec_step.nftables.path });
    if (!load.ok) return 1;
    const list = try c.run(&.{ "nft", "-s", "list", "ruleset" });
    try out.writeAll(list.stdout);
    try out.flush();
    return if (list.ok) 0 else 1;
}

pub const Check = *const fn (c: *step.Ctx, r: *report.Report) anyerror!void;

/// The check of each runtime entry, by requirement ID.
pub const checks = [_]struct { []const u8, Check }{
    .{ "R-BASE-02", identity.packagesAndFiles },
    .{ "R-BASE-03", resources.resources },
    .{ "R-INST-02", identity.stageAndNames },
    .{ "R-INST-03", base.marker },
    .{ "R-INST-05", boot_checks.luks },
    .{ "R-DESK-06", boot_checks.skins },
    .{ "R-TOOL-01", shell.shell },
    .{ "R-TOOL-02", tools.present },
    .{ "R-TOOL-03", tools.zig },
    .{ "R-TOOL-04", tools.examples },
    .{ "R-TOOL-05", tools.manuals },
    .{ "R-NET-01", network.netplanFiles },
    .{ "R-NET-02", network.commands },
    .{ "R-NET-03", network.generate },
    .{ "R-NET-04", network.ssh },
    .{ "R-NET-05", network.resolver },
    .{ "R-SEC-01", security.firewall },
    .{ "R-SEC-02", hardening.apparmor },
    .{ "R-SEC-03", security.updates },
    .{ "R-SEC-04", hardening.settings },
    .{ "R-SEC-05", security.listeners },
    .{ "R-PIPE-04", archive.keyring },
    .{ "R-SEC-08", archive.signed },
    .{ "R-SEC-10", options.options },
    .{ "R-SEC-11", hardening.coreLimit },
    .{ "R-SEC-12", printing.printing },
    .{ "R-RT-01", core.core },
};

comptime {
    @setEvalBranchQuota(4000);
    for (table.entries) |e| {
        var n = 0;
        for (checks) |ch| n += @intFromBool(std.mem.eql(u8, ch[0], e.id));
        if (n != @intFromBool(e.kind == .runtime))
            @compileError("doctor: " ++ e.id ++ " needs one check if runtime, else none");
    }
}

/// The check of `id`, or null.
pub fn checkOf(id: []const u8) ?Check {
    for (checks) |ch| if (std.mem.eql(u8, ch[0], id)) return ch[1];
    return null;
}

/// Runs every runtime check into `r` in table order; a check that errors is a failure of its
/// requirement, so one broken check never hides the others.
pub fn runChecks(c: *step.Ctx, r: *report.Report) !void {
    for (table.entries) |e| {
        const check = checkOf(e.id) orelse continue;
        check(c, r) catch |err| try r.add(.fail, e.id, "check could not run: {t}", .{err});
    }
}

/// The system's processes, with the system path and `C.UTF-8` (02-base sec. 1).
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
    var out_buf: [4096]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), io, &out_buf);
    const out = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    // 05 ZW-01: called as `zethro`, the doctor answers `zethro why`, for any user.
    const called = std.fs.path.basename(argv[0]);
    if (std.mem.eql(u8, called, "zethro")) return whyMain(init, argv[1..], out);
    const run_mode = mode(argv[1..]) orelse {
        try out.writeAll(usage);
        try out.flush();
        return 3;
    };
    if (try anyUser(arena, io, out, run_mode)) |code| return code;
    if (std.os.linux.geteuid() != 0) {
        try @import("args.zig").notRoot(out, "zethro-doctor");
        try out.flush();
        return 3;
    }
    var root = try Io.Dir.cwd().openDir(io, "/", .{});
    defer root.close(io);
    // No command of root's starts in the directory the caller stood in.
    try std.process.setCurrentDir(io, root);
    var env: std.process.Environ.Map = .init(arena);
    try env.put("PATH", "/usr/sbin:/usr/bin:/sbin:/bin");
    try env.put("LANG", "C.UTF-8");
    var system: System = .{ .gpa = init.gpa, .io = io, .env = &env };
    // 07-security sec. 5: the doctor writes nothing, its command log included.
    var discard_buf: [256]u8 = undefined;
    var discard: Io.Writer.Discarding = .init(&discard_buf);
    const efi = if (root.access(io, "sys/firmware/efi", .{})) true else |_| false;
    var c: step.Ctx = .{
        .arena = arena,
        .io = io,
        .root = root,
        .root_path = "/",
        .sys = .{ .ptr = &system, .runFn = System.run },
        .log = &discard.writer,
        .edition = .server,
        .firmware = if (efi) .uefi else .bios,
        .upstream = try upstream.parse(init.gpa, arena, @embedFile("conf_upstream")),
    };
    c.full = run_mode == .full;
    if (run_mode == .list_managed_ruleset) return listManagedRuleset(&c, out);
    const edition = try c.read("etc/zethro/edition") orelse "";
    const name = std.mem.trimEnd(u8, edition, "\n");
    c.edition = std.meta.stringToEnum(step.Edition, name) orelse .server;
    var r: report.Report = .{ .arena = arena };
    try runChecks(&c, &r);
    try r.write(out);
    try out.flush();
    return r.exitStatus();
}

/// The modes any user runs: the usage (05 DV-03) and the reboot notice (07 sec. 3).
fn anyUser(arena: std.mem.Allocator, io: Io, out: *Io.Writer, m: Mode) !?u8 {
    switch (m) {
        .help => try out.writeAll(usage),
        .reboot_notice => {
            var boot = try Io.Dir.cwd().openDir(io, "/boot", .{ .iterate = true });
            defer boot.close(io);
            const uts = std.posix.uname();
            try notice.write(arena, io, boot, std.mem.sliceTo(&uts.release, 0), out);
        },
        else => return null,
    }
    try out.flush();
    return 0;
}

/// 05 ZW-01 to ZW-04: `zethro why <argument>`, read-only, as any user; 0 for a Zethro
/// answer, 1 for `not a Zethro line`, 2 for a usage error.
fn whyMain(init: std.process.Init, argv: []const []const u8, out: *Io.Writer) !u8 {
    const why_usage = "usage: zethro why <path | package | port>\n";
    if (argv.len == 1 and std.mem.eql(u8, argv[0], "--help")) {
        try out.writeAll(why_usage);
        try out.flush();
        return 0;
    }
    if (argv.len != 2 or !std.mem.eql(u8, argv[0], "why")) {
        try out.writeAll(why_usage);
        try out.flush();
        return 2;
    }
    const io = init.io;
    const arena = init.arena.allocator();
    var root = try Io.Dir.cwd().openDir(io, "/", .{});
    defer root.close(io);
    var env: std.process.Environ.Map = .init(arena);
    try env.put("PATH", "/usr/sbin:/usr/bin:/sbin:/bin");
    try env.put("LANG", "C.UTF-8");
    var system: System = .{ .gpa = init.gpa, .io = io, .env = &env };
    var discard_buf: [256]u8 = undefined;
    var discard: Io.Writer.Discarding = .init(&discard_buf);
    var c: step.Ctx = .{
        .arena = arena,
        .io = io,
        .root = root,
        .root_path = "/",
        .sys = .{ .ptr = &system, .runFn = System.run },
        .log = &discard.writer,
        .edition = .server,
        .firmware = .bios,
    };
    const zethro = try why.answer(&c, out, argv[1]);
    try out.flush();
    return if (zethro) 0 else 1;
}

const testing = std.testing;
const fake = @import("setup/fake.zig");

test {
    _ = @import("why.zig");
    _ = @import("doctor/checks/identity.zig");
    _ = @import("doctor/report.zig");
    _ = @import("doctor/checks/base.zig");
    _ = @import("doctor/checks/network.zig");
    _ = @import("doctor/checks/shell.zig");
    _ = @import("doctor/checks/hardening.zig");
    _ = @import("doctor/checks/printing_test.zig");
    _ = @import("doctor/notice.zig");
    _ = @import("doctor/checks/security.zig");
    _ = @import("doctor/checks/resources.zig");
    _ = @import("doctor/checks/options.zig");
    _ = @import("doctor/checks/core.zig");
    _ = @import("setup/users.zig");
}

test "every runtime entry has its check; matrix and build entries have none" {
    var runtime: usize = 0;
    for (table.entries) |e| switch (e.kind) {
        .runtime => {
            runtime += 1;
            try testing.expect(checkOf(e.id) != null);
        },
        .matrix, .build => {
            try testing.expect(checkOf(e.id) == null);
            try testing.expect(e.note.len > 0);
        },
    };
    try testing.expectEqual(runtime, checks.len);
    try testing.expect(runtime >= 10);
}

test "mode: no argument runs the checks; the internal listing mode; anything else is refused" {
    try testing.expectEqual(Mode.checks, mode(&.{}).?);
    try testing.expectEqual(Mode.list_managed_ruleset, mode(&.{"--list-managed-ruleset"}).?);
    try testing.expect(mode(&.{"--fix"}) == null);
    try testing.expect(mode(&.{ "--list-managed-ruleset", "x" }) == null);
    // 05 DV-03: --help, as any user.
    try testing.expectEqual(Mode.help, mode(&.{"--help"}).?);
    // 09 sec. 5, D10.12: the examples are built with --full alone.
    try testing.expectEqual(Mode.full, mode(&.{"--full"}).?);
    try testing.expect(mode(&.{ "--full", "--help" }) == null);
}

test "notRoot: a root-only command says how to run it (05 DV-03)" {
    var w: Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    try @import("args.zig").notRoot(&w.writer, "zethro-doctor");
    try testing.expectEqualStrings(
        "zethro-doctor: run it as root: sudo zethro-doctor\n",
        w.written(),
    );
}

test "an empty system fails; a check that errors becomes a failure line, not a crash" {
    var t = try fake.Root.init();
    defer t.deinit();
    try t.fake.answer("nproc", "2\n");
    var r: report.Report = .{ .arena = t.ctx.arena };
    try runChecks(&t.ctx, &r);
    try testing.expect(r.count(.fail) > 0);
    try testing.expectEqual(@as(u8, 1), r.exitStatus());
}
