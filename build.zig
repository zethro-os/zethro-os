// SPDX-License-Identifier: BSD-2-Clause
//! The pipeline of 08-pipeline sec. 1; `zig build` is the only entry point (D-08, STANDARD
//! LG-04). Steps not yet built fail with the increment that brings them. Targets, options
//! and links live here only (STYLE B19).

const std = @import("std");
const builtin = @import("builtin");

comptime {
    // LG-01: Zig 0.17.0 exactly; a version change is its own increment (LG-04).
    const required = std.SemanticVersion.parse("0.17.0") catch unreachable;
    if (builtin.zig_version.order(required) != .eq)
        @compileError("Zethro OS builds with Zig 0.17.0 exactly (STANDARD LG-01)");
}

/// The pinned base (02-base sec. 1, 03-installer sec. 1), validated by its type at compile
/// time and by `base.validate` in the lint.
const pin: base.Base = @import("conf/base.zon");
const base = @import("tools/base.zig");

const manifest: struct {
    name: @EnumLiteral(),
    version: []const u8,
    fingerprint: u64,
    minimum_zig_version: []const u8,
    dependencies: struct {},
    paths: []const []const u8,
} = @import("build.zig.zon");

/// `MAJOR.MINOR` of the manifest version (01-overview sec. 5).
const version = manifest.version[0..std.mem.lastIndexOfScalar(u8, manifest.version, '.').?];

/// Test roots; between them they reach every file under tools/, whose test blocks run
/// with the root that imports them.
const test_roots = [_][]const u8{
    "lint", "matrix", "image", "setup", "pkg", "doctor", "coverage", "theme", "installer",
};

const Edition = data.Edition;
const quick_cells = data.quick_cells;

pub fn build(b: *std.Build) void {
    // LG-01: binaries target x86-64-v3; A7: ReleaseSafe keeps the safety checks on.
    const target = b.standardTargetOptions(.{ .default_target = .{
        .cpu_arch = .x86_64,
        .os_tag = .linux,
        .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64_v3 },
    } });
    const optimize: std.builtin.OptimizeMode = .ReleaseSafe;
    const paths: Paths = .options(b);
    const edition = b.option(Edition, "edition", "Edition of the image; both without it");
    const with_test = b.option(bool, "test", "Also build the test image (IN-06)") orelse false;

    const tool_target = buildMachine(b);
    const lint = addTool(b, "lint", tool_target, optimize);
    const matrix = addTool(b, "matrix", tool_target, optimize);
    const image = addTool(b, "image", tool_target, optimize);
    const tools_step = b.step("tools", "The Zethro tools");
    // 03-installer ST-08, 09-testing sec. 5, IN-11: setup and doctor with their packages
    // (08-pipeline sec. 3), the installer's tool on the image.
    const setup = shipped(b, tools_step, "zethro-setup", "setup", target, optimize);
    const doctor = shipped(b, tools_step, "zethro-doctor", "doctor", target, optimize);
    const di = shipped(b, tools_step, "zethro-di", "installer", target, optimize);
    const theme = themeRun(b, optimize, paths.cache);
    var pkg = pkgRun(b, addTool(b, "pkg", target, optimize), setup, doctor, theme);
    pkg.di = di;
    const test_step = testStep(b, target, optimize);
    const lint_step = lintStep(b, lint);

    const check = b.step("check", "Lint, unit tests, quick matrix");
    check.dependOn(lint_step);
    check.dependOn(test_step);
    check.dependOn(quickMatrix(b, matrix, image, paths, pkg));

    const image_step = b.step(
        "image",
        "The installer image of one edition, both without -Dedition",
    );
    for ([_]Edition{ .server, .desktop }) |e| {
        if (edition != null and edition.? != e) continue;
        image_step.dependOn(imageRun(b, image, paths, e, "product", pkg));
        if (with_test) image_step.dependOn(imageRun(b, image, paths, e, "test", pkg));
    }
    stub(b, "repo", "The zethro apt repository", "D07.1");
    stub(b, "matrix", "The full QEMU matrix", "D08.1");
    stub(b, "site", "The website", "D09.1");
    stub(b, "release", "Everything, signed", "D10.1");
}

const skin_dir = "zig-out/installer-skin";
/// `zig build theme`: the tree of `zethro-theme` under `zig-out/theme` (04 TH-01); with
/// -Dcache also the installer skin, its wordmark in the pool's Inter (BT-01, BT-04).
fn themeRun(b: *std.Build, optimize: std.builtin.OptimizeMode, cache: ?[]const u8) *std.Build.Step {
    const m = libcModule(b, "theme", optimize);
    const exe = b.addExecutable(.{ .name = "theme", .root_module = m });
    b.installArtifact(exe);
    const run = b.addRunArtifact(exe);
    run.setCwd(b.path(""));
    run.addArgs(&.{ "--root", ".", "--out", "zig-out/theme", "--version", version });
    if (cache) |c| run.addArgs(&.{
        "--skin",     skin_dir,
        "--font-deb", b.fmt("{s}/fetch/fonts-inter_4.1+ds-1_all.deb", .{c}),
    });
    run.has_side_effects = true;
    passes(run, "theme: ");
    const step = b.step("theme", "The theme tree of zethro-theme");
    step.dependOn(&run.step);
    return &run.step;
}

fn testStep(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step {
    const test_step = b.step("test", "Unit tests of the tools");
    for (test_roots) |name| {
        const m = if (std.mem.eql(u8, name, "theme"))
            libcModule(b, name, optimize)
        else
            module(b, name, target, optimize);
        const t = b.addTest(.{ .root_module = m });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }
    return test_step;
}

/// 04 TH-02: the theme tool loads librsvg and cairo through dlopen, so it links Debian's C
/// library dynamically (STANDARD LG-01), on plain x86-64-v3.
fn libcModule(
    b: *std.Build,
    name: []const u8,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Module {
    const m = module(b, name, b.resolveTargetQuery(.{
        .cpu_arch = .x86_64,
        .os_tag = .linux,
        .abi = .gnu,
        .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64_v3 },
    }), optimize);
    m.link_libc = true;
    return m;
}

/// LG-01 exception: the build-machine tools `image`, `matrix` and `lint` on x86-64-v3 with
/// the `sha` feature, so an image's SHA-256 runs on the CPU's instructions. They never ship.
fn buildMachine(b: *std.Build) std.Build.ResolvedTarget {
    return b.resolveTargetQuery(.{
        .cpu_arch = .x86_64,
        .os_tag = .linux,
        .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64_v3 },
        .cpu_features_add = std.Target.x86.featureSet(&.{.sha}),
    });
}

/// `zig build lint`: the repository lint, `zig fmt --check`, and the preseed files through
/// their consumer (IN-04).
fn lintStep(b: *std.Build, lint: *std.Build.Step.Compile) *std.Build.Step {
    const lint_step = b.step("lint", "Lint of sources, configuration and documents");
    const run_lint = b.addRunArtifact(lint);
    run_lint.setCwd(b.path(""));
    run_lint.addArg(".");
    run_lint.has_side_effects = true;
    lint_step.dependOn(&run_lint.step);
    const sources = &.{ b.path("build.zig"), b.path("build_data.zig"), b.path("tools") };
    const fmt = b.addFmt(.{ .paths = sources, .check = true });
    lint_step.dependOn(&fmt.step);
    // IN-04: the preseed files validated by their consumer.
    for ([_][]const u8{ "conf/preseed/zethro.cfg", "conf/preseed/test.cfg" }) |cfg| {
        const checkonly = b.addSystemCommand(&.{ "debconf-set-selections", "--checkonly" });
        checkonly.addFileArg(b.path(cfg));
        lint_step.dependOn(&checkonly.step);
    }
    return lint_step;
}

/// The quick cells and the files compiled into the tools (`build_data.zig`).
const data = @import("build_data.zig");
const embedded = data.files;

fn module(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Module {
    const m = b.createModule(.{
        .root_source_file = b.path(b.fmt("tools/{s}.zig", .{name})),
        .target = target,
        .optimize = optimize,
    });
    // IN-01, ST-08, ST-09: the recipe, the lists and the managed files of the repository.
    for (embedded) |e| m.addAnonymousImport(e[0], .{ .root_source_file = b.path(e[1]) });
    return m;
}

/// A tool that ships, from `tools/<root>.zig`, installed by `zig build tools`.
fn shipped(
    b: *std.Build,
    tools_step: *std.Build.Step,
    name: []const u8,
    root: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const m = module(b, root, target, optimize);
    const exe = b.addExecutable(.{ .name = name, .root_module = m });
    tools_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    return exe;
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

/// The Zethro packages and the `pkg` step that writes them.
const Pkg = struct {
    step: *std.Build.Step,
    /// The tool packages alone, and the theme package alone: an image waits for what it carries.
    tools: *std.Build.Step,
    theme_step: *std.Build.Step,
    /// The theme run, which also writes the installer skin (04 BT-01).
    skin_step: *std.Build.Step,
    /// The installer's tool `zethro-di` (03-installer IN-11), set after `pkgRun`.
    di: ?*std.Build.Step.Compile = null,
};

/// The file `pkg` writes for the package `name`.
fn deb(b: *std.Build, name: []const u8, arch: []const u8) []const u8 {
    return b.fmt("zig-out/pkg/{s}_{s}_{s}.deb", .{ name, manifest.version, arch });
}

/// `zig build pkg`: the Zethro packages at the manifest version, under `zig-out/pkg`.
fn pkgRun(
    b: *std.Build,
    tool: *std.Build.Step.Compile,
    setup: *std.Build.Step.Compile,
    doctor: *std.Build.Step.Compile,
    theme: *std.Build.Step,
) Pkg {
    const step = b.step("pkg", "The Debian packages");
    const tools = b.step("pkg-tools", "The packages of zethro-setup and zethro-doctor");
    for ([_]*std.Build.Step.Compile{ setup, doctor }) |exe| {
        const run = pkgCall(b, tool, exe.name, "amd64", &.{"--exe"});
        run.addArtifactArg(exe);
        tools.dependOn(&run.step);
    }
    // 05 DV-01: the examples, files of the repository only.
    tools.dependOn(&pkgCall(b, tool, "zethro-examples", "all", &.{}).step);
    // 04 TH-01: the theme package from the tree of `zig build theme`.
    const run = pkgCall(b, tool, "zethro-theme", "all", &.{ "--tree", "zig-out/theme" });
    run.step.dependOn(theme);
    step.dependOn(tools);
    step.dependOn(&run.step);
    return .{
        .step = step,
        .tools = tools,
        .theme_step = &run.step,
        .skin_step = theme,
    };
}

/// One run of `pkg` for the package `name`, which must report its file; `extra` comes last.
fn pkgCall(
    b: *std.Build,
    tool: *std.Build.Step.Compile,
    name: []const u8,
    arch: []const u8,
    extra: []const []const u8,
) *std.Build.Step.Run {
    const run = b.addRunArtifact(tool);
    run.setCwd(b.path(""));
    run.addArgs(&.{ "--name", name, "--root", ".", "--version", manifest.version });
    run.addArgs(&.{ "--out", "zig-out/pkg" });
    run.addArgs(extra);
    run.has_side_effects = true;
    passes(run, b.fmt("pkg: zig-out/pkg/{s}_{s}_{s}.deb\n", .{ name, manifest.version, arch }));
    return run;
}

/// Local paths given with -D: never in the repository (CS-02).
const Paths = struct {
    base: ?[]const u8,
    cache: ?[]const u8,
    run: ?[]const u8,
    fn options(b: *std.Build) Paths {
        return .{
            .base = b.option([]const u8, "base", "The base image of conf/base.zon (a local file)"),
            .cache = b.option([]const u8, "cache", "Directory for derived files and images"),
            .run = b.option([]const u8, "run", "Tmpfs of the cells' disks; default <cache>/run"),
        };
    }
};

/// One run of the image builder; fails as not run without -Dbase and -Dcache.
fn imageRun(
    b: *std.Build,
    image: *std.Build.Step.Compile,
    paths: Paths,
    e: Edition,
    variant: []const u8,
    pkg: Pkg,
) *std.Build.Step {
    const missing = "image not built: give -Dbase=<base image> and -Dcache=<dir>";
    const base_iso = paths.base orelse return &b.addFail(missing).step;
    const cache = paths.cache orelse return &b.addFail("image not built: give -Dcache=<dir>").step;
    const run = b.addRunArtifact(image);
    run.setCwd(b.path(""));
    const setup = deb(b, "zethro-setup", "amd64");
    const doctor = deb(b, "zethro-doctor", "amd64");
    run.addArgs(&.{
        "--base",    base_iso, "--sha256",   pin.image.sha256,
        "--cache",   cache,    "--edition",  @tagName(e),
        "--version", version,  "--variant",  variant,
        "--root",    ".",      "--setup",    setup,
        "--doctor",  doctor,   "--examples", deb(b, "zethro-examples", "all"),
        // 03-installer IN-11, IN-12: the skin and the installer's tool.
        "--skin",    skin_dir, "--di",
    });
    run.step.dependOn(pkg.tools);
    run.addArtifactArg(pkg.di.?);
    run.step.dependOn(pkg.skin_step);
    if (e == .desktop) {
        run.addArgs(&.{ "--theme", deb(b, "zethro-theme", "all") });
        run.step.dependOn(pkg.theme_step);
    }
    run.has_side_effects = true;
    const suffix = if (std.mem.eql(u8, variant, "test")) "-test" else "";
    const iso = b.fmt("zethro-os-{s}-{t}-amd64{s}.iso", .{ version, e, suffix });
    passes(run, b.fmt("image: {s}/{s}\n", .{ cache, iso }));
    return &run.step;
}

/// The quick matrix of 09-testing sec. 2: both test images at once, each cell as soon as its
/// image is built (sec. 3, speed); without -Dbase and -Dcache it fails as not run (rule 11).
fn quickMatrix(
    b: *std.Build,
    matrix: *std.Build.Step.Compile,
    image: *std.Build.Step.Compile,
    paths: Paths,
    pkg: Pkg,
) *std.Build.Step {
    const cache = paths.cache orelse return &b.addFail(
        "quick matrix not run: give -Dbase=<base image> and -Dcache=<dir> (tests/matrix/README.md)",
    ).step;
    if (paths.base == null)
        return &b.addFail("quick matrix not run: give -Dbase=<base image>").step;
    // One test image per edition, side by side, each with its own pool part, stage and key.
    const server = imageRun(b, image, paths, .server, "test", pkg);
    const desktop = imageRun(b, image, paths, .desktop, "test", pkg);
    // 09-testing MX-03: the cells' disks on a tmpfs.
    const run_dir = paths.run orelse b.fmt("{s}/run", .{cache});
    const step = b.step("quick-matrix", "The quick matrix cells");
    for (quick_cells, 0..) |c, i| {
        const iso = b.fmt("{s}/zethro-os-{s}-{t}-amd64-test.iso", .{ cache, version, c.edition });
        const keys = b.fmt("{s}/test-key-{t}", .{ cache, c.edition });
        const run = b.addRunArtifact(matrix);
        run.setCwd(b.path(""));
        run.addArgs(&.{
            "--cell",     c.name,         "--expect", b.fmt("tests/matrix/{s}.expect", .{c.name}),
            "--image",    iso,            "--sums",   b.fmt("{s}.sha256", .{iso}),
            "--firmware", c.firmware,     "--cpus",   c.cpus,
            "--memory",   c.memory,       "--disk",   "16",
            "--out",      "zig-out/test", "--key",    b.fmt("{s}/id_ed25519", .{keys}),
            "--timeout",  c.timeout,      "--port",   c.port,
            "--user",     "tester",       "--run",    run_dir,
        });
        // IN-06: the passphrase kept beside the key; 09-testing MX-08: the static address.
        if (c.encrypted) run.addArgs(&.{ "--passphrase", b.fmt("{s}/passphrase", .{keys}) });
        if (c.guest) |g| run.addArgs(&.{ "--guest", g });
        run.has_side_effects = true;
        passes(run, b.fmt("ok   {s} ", .{c.name}));
        run.step.dependOn(if (c.edition == .server) server else desktop);
        // 09-testing MX-07: at most three cells at once; the step's dependencies are the cells.
        const earlier = step.dependencies.items;
        if (i >= data.parallel_cells) run.step.dependOn(earlier[i - data.parallel_cells]);
        step.dependOn(&run.step);
    }
    return step;
}

/// 09-testing sec. 3, speed: a tool's output is captured, not inherited (no other step runs
/// while one holds the terminal); a step passes on status 0 and the tool's success line.
fn passes(run: *std.Build.Step.Run, line: []const u8) void {
    run.expectStdOutMatch(line);
}

fn stub(b: *std.Build, name: []const u8, what: []const u8, increment: []const u8) void {
    const msg = "zig build {s}: not implemented; arrives in {s} (docs/execution_plan.md)";
    b.step(name, what).dependOn(&b.addFail(b.fmt(msg, .{ name, increment })).step);
}
