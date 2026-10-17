// SPDX-License-Identifier: BSD-2-Clause
//! The pipeline of 08-pipeline sec. 1; `zig build` is the only entry point (D-08, HACKING
//! LG-04). Steps not yet built fail with the increment that brings them. Targets, options
//! and links live here only (STYLE B19).

const std = @import("std");
const builtin = @import("builtin");

comptime {
    // LG-01: Zig 0.17.0 exactly; a version change is its own increment (LG-04).
    const required = std.SemanticVersion.parse("0.17.0") catch unreachable;
    if (builtin.zig_version.order(required) != .eq)
        @compileError("Zethro OS builds with Zig 0.17.0 exactly (HACKING LG-01)");
}

/// SHA-256 of the stock image the quick matrix boots until D01.2 brings Zethro images:
/// debian-13.0.0-amd64-DVD-1.iso, from Debian's signed SHA256SUMS (evidence/D01.1.md).
const stock_sha256 = "c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92";

/// Test roots; between them they reach every file under tools/, whose test blocks run
/// with the root that imports them.
const test_roots = [_][]const u8{ "lint", "matrix" };

pub fn build(b: *std.Build) void {
    // LG-01: binaries target x86-64-v3; A7: ReleaseSafe keeps the safety checks on.
    const target = b.standardTargetOptions(.{ .default_target = .{
        .cpu_arch = .x86_64,
        .os_tag = .linux,
        .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64_v3 },
    } });
    const optimize: std.builtin.OptimizeMode = .ReleaseSafe;
    const fixture = b.option([]const u8, "fixture", "Stock Debian image for the quick matrix");

    const lint = addTool(b, "lint", target, optimize);
    const matrix = addTool(b, "matrix", target, optimize);

    const test_step = b.step("test", "Unit tests of the tools");
    for (test_roots) |name| {
        const t = b.addTest(.{ .root_module = module(b, name, target, optimize) });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }

    const lint_step = b.step("lint", "Lint of sources, configuration and documents");
    const run_lint = b.addRunArtifact(lint);
    run_lint.setCwd(b.path(""));
    run_lint.addArg(".");
    run_lint.has_side_effects = true;
    lint_step.dependOn(&run_lint.step);
    const fmt = b.addFmt(.{ .paths = &.{ b.path("build.zig"), b.path("tools") }, .check = true });
    lint_step.dependOn(&fmt.step);

    const check = b.step("check", "Lint, unit tests, quick matrix");
    check.dependOn(lint_step);
    check.dependOn(test_step);
    check.dependOn(quickMatrix(b, matrix, fixture));

    stub(b, "image", "The installer image", "D01.2");
    stub(b, "tools", "The Zethro tools", "D02.1 (setup), D02.2 (doctor), D07.1 (update)");
    stub(b, "pkg", "The Debian packages", "D07.1");
    stub(b, "repo", "The zethro apt repository", "D07.1");
    stub(b, "matrix", "The full QEMU matrix", "D08.1");
    stub(b, "site", "The website", "D09.1");
    stub(b, "release", "Everything, signed", "D10.1");
}

fn module(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path(b.fmt("tools/{s}.zig", .{name})),
        .target = target,
        .optimize = optimize,
    });
}

fn addTool(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const exe = b.addExecutable(
        .{ .name = name, .root_module = module(b, name, target, optimize) },
    );
    b.installArtifact(exe);
    return exe;
}

/// The quick matrix of 09-testing sec. 2. Until D01.2 builds Zethro images it is the one
/// UEFI cell that boots the stock fixture; without `-Dfixture` the step fails as not run
/// (AGENTS.md rule 11).
fn quickMatrix(
    b: *std.Build,
    matrix: *std.Build.Step.Compile,
    fixture: ?[]const u8,
) *std.Build.Step {
    const image = fixture orelse return &b.addFail(
        "quick matrix not run: give the stock image with -Dfixture=<path> (tests/matrix/README.md)",
    ).step;
    const run = b.addRunArtifact(matrix);
    run.setCwd(b.path(""));
    run.addArgs(&.{
        "--cell",     "stock-uefi",   "--expect", "tests/matrix/stock-uefi.expect",
        "--image",    image,          "--sha256", stock_sha256,
        "--firmware", "uefi",         "--cpus",   "2",
        "--memory",   "2048",         "--disk",   "16",
        "--out",      "zig-out/test",
    });
    run.has_side_effects = true;
    return &run.step;
}

fn stub(b: *std.Build, name: []const u8, what: []const u8, increment: []const u8) void {
    const msg = b.fmt(
        "zig build {s}: not implemented; arrives in {s} (docs/execution_plan.md)",
        .{ name, increment },
    );
    b.step(name, what).dependOn(&b.addFail(msg).step);
}
