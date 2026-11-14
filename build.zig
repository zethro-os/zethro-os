// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The pipeline of 08-pipeline sec. 1; `zig build` is the only entry point (D-08, STANDARD
//! LG-04). Targets, options and links live here only (STYLE B19).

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
    "lint",      "matrix", "image", "setup",  "pkg",      "doctor", "coverage", "theme",
    "installer", "repo",   "serve", "update", "previous", "site",   "release",  "verify/main",
};

const Edition = data.Edition;
const pkgs = @import("build_pkg.zig");
const Pkg = pkgs.Pkg;
/// 08-pipeline RP-04: the repository's address and the release key's pin (PB-04).
const repo_conf: pkgs.RepoConf = @import("conf/repo.zon");
const bm = @import("build_matrix.zig");
const br = @import("build_release.zig");
const cells = @import("tools/cells.zig");
/// 09-testing MX-12: the previous release.
const matrix_conf: struct { previous: []const u8 } = @import("conf/matrix.zon");

pub fn build(b: *std.Build) void {
    // LG-01: the shipped binaries target x86-64-v2; A7: ReleaseSafe keeps the safety checks on.
    const target = b.standardTargetOptions(.{ .default_target = .{
        .cpu_arch = .x86_64,
        .os_tag = .linux,
        .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64_v2 },
    } });
    const optimize: std.builtin.OptimizeMode = .ReleaseSafe;
    var paths: Paths = .options(b);
    const edition = b.option(Edition, "edition", "Edition of the image; both without it");
    const with_test = b.option(bool, "test", "Also build the test image (IN-06)") orelse false;
    const tool_target = buildMachine(b);
    const lint = addTool(b, "lint", tool_target, optimize);
    const matrix = addTool(b, "matrix", tool_target, optimize);
    const image = addTool(b, "image", tool_target, optimize);
    if (paths.base == null) if (paths.cache) |c| fetchBase(b, image, &paths, c);
    const tools_step = b.step("tools", "The Zethro tools");
    // 03 ST-08, IN-11, 09 sec. 5, 08 sec. 3 and RP-10: the tools, with their packages.
    const setup = shipped(b, tools_step, "zethro-setup", "setup", target, optimize);
    const doctor = shipped(b, tools_step, "zethro-doctor", "doctor", target, optimize);
    const update = shipped(b, tools_step, "zethro-update", "update", target, optimize);
    const theme = themeRun(b, optimize, paths.cache);
    const pkg_tool = addTool(b, "pkg", target, optimize);
    const verify = shipped(b, tools_step, "zethro-verify", "verify/main", target, optimize);
    var pkg = pkgs.pkgRun(b, pkg_tool, setup, doctor, update, verify, theme, manifest.version);
    pkg.di = shipped(b, tools_step, "zethro-di", "installer", target, optimize);
    // 08-pipeline PB-04, RP-02 to RP-06: the keyrings, the repositories, the file server.
    const repo_tool = addTool(b, "repo", tool_target, optimize);
    pkgs.keyrings(b, &pkg, .{ pkg_tool, repo_tool }, paths.cache, paths.release_key, repo_conf);
    const serve = serveTool(b, tool_target, optimize);
    const previous = addTool(b, "previous", tool_target, optimize);
    const t: bm.Tools = .{
        .matrix = matrix,
        .image = image,
        .repo = repo_tool,
        .serve = serve,
        .previous = previous,
        .pkg = pkg_tool,
    };
    var mc: bm.Ctx = .{
        .b = b,
        .t = t,
        .paths = paths.forMatrix(),
        .pkg = pkg,
        .version = version,
        .base_sha256 = pin.image.sha256,
        .url = repo_conf.url,
        .previous_tag = matrix_conf.previous,
    };
    const check = b.step("check", "Lint, unit tests, quick matrix");
    for ([_]*std.Build.Step{ lintStep(b, lint), testStep(b, target, optimize), bm.quick(&mc) }) |s|
        check.dependOn(s);
    imageStep(&mc, edition, with_test);
    _ = bm.full(&mc);
    const repo_step = b.step("repo", "The zethro apt repository");
    repo_step.dependOn(pkgs.releaseRepo(b, repo_tool, pkg, paths.release_key, null));
    const site = siteStep(b, tool_target, optimize);
    releaseSteps(b, &mc, .{ tool_target, optimize }, site, repo_tool, paths);
}

/// 08-pipeline sec. 6: the point release, the release, its publication and its check.
fn releaseSteps(
    b: *std.Build,
    mc: *bm.Ctx,
    t: struct { std.Build.ResolvedTarget, std.builtin.OptimizeMode },
    site: *std.Build.Step.Compile,
    repo_tool: *std.Build.Step.Compile,
    paths: Paths,
) void {
    br.steps(.{
        .b = b,
        .release = addTool(b, "release", t[0], t[1]),
        .verifier = mc.pkg.verify,
        .site = site,
        .repo_tool = repo_tool,
        .full_version = manifest.version,
        .url = repo_conf.url,
        .pin = repo_conf.key,
        .cache = paths.cache,
        .release_key = paths.release_key,
        .handover = b.option([]const u8, "handover", "release: the signing handover (RL-11)"),
        .signed = b.option([]const u8, "signed", "release-adopt: the signatures (RL-12)"),
        .commit = b.option(bool, "commit", "point-release: commit on dev/point-*") orelse false,
        .push = b.option(bool, "push", "point-release: push that branch") orelse false,
        .publish = b.option([]const u8, "publish", "publish: the repository's document root"),
        .verify_url = b.option([]const u8, "url", "release-verify: the repository's address"),
    }, mc);
}

/// `zig build image`: the product image of each edition asked for; with -Dtest also the test
/// image of the variant of the edition's quick cell (MX-13).
fn imageStep(mc: *bm.Ctx, edition: ?Edition, with_test: bool) void {
    const what = "The installer image of an edition, both without -Dedition";
    const image_step = mc.b.step("image", what);
    for ([_]Edition{ .server, .desktop }) |e| {
        if (edition != null and edition.? != e) continue;
        image_step.dependOn(bm.imageRun(mc, @fromBackingInt(@intCast(@backingInt(e))), null));
        const q = cells.quick[@backingInt(e)];
        if (with_test) image_step.dependOn(bm.imageRun(mc, q.edition, bm.imageOf(q)));
    }
}

/// 08-pipeline WS-01: `zig build site`, the website in `zig-out/site/`, checked (WS-06).
fn siteStep(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const sums = b.option([]const u8, "sums", "The release's SHA256SUMS for the site (WS-02)");
    const tool = addTool(b, "site", target, optimize);
    const run = b.addRunArtifact(tool);
    run.setCwd(b.path(""));
    run.addArgs(&.{ "--root", ".", "--out", "zig-out/site", "--version", version });
    run.addArgs(&.{ "--repo", repo_conf.url });
    if (sums) |s| run.addArgs(&.{ "--sums", s });
    run.has_side_effects = true;
    passes(run, "site: ");
    b.step("site", "The website (08-pipeline sec. 5)").dependOn(&run.step);
    return tool;
}

/// 09-testing MX-09: the runner's file server of the test repository.
fn serveTool(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    return b.addExecutable(.{
        .name = "repo-serve",
        .root_module = module(b, "serve", target, optimize),
    });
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
    const sources = &.{
        b.path("build.zig"), b.path("build_data.zig"), b.path("build_pkg.zig"), b.path("tools"),
    };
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

/// Local paths given with -D: never in the repository (CS-02).
const Paths = struct {
    base: ?[]const u8,
    cache: ?[]const u8,
    run: ?[]const u8,
    /// 08-pipeline PB-04: the public half of the release key; its secret half is the owner's.
    release_key: ?[]const u8,
    /// PB-05: the fetch of the base image into the cache, when -Dbase is not given.
    base_step: ?*std.Build.Step = null,
    fn forMatrix(p: Paths) bm.Paths {
        return .{
            .base = p.base,
            .cache = p.cache,
            .run = p.run,
            .release_key = p.release_key,
            .base_step = p.base_step,
        };
    }
    fn options(b: *std.Build) Paths {
        return .{
            .base = b.option([]const u8, "base", "The base image of conf/base.zon (a local file)"),
            .cache = b.option([]const u8, "cache", "Directory for derived files and images"),
            .run = b.option([]const u8, "run", "Tmpfs of the cells' disks; default <cache>/run"),
            .release_key = b.option([]const u8, "release-key", "The release key's public half"),
        };
    }
};

/// 03-installer sec. 1, PB-05: without -Dbase, the netinst of `conf/base.zon` fetched once
/// into `<cache>/fetch/<name>/`, checked against Debian's signed sums and the pin.
fn fetchBase(b: *std.Build, image: *std.Build.Step.Compile, paths: *Paths, cache: []const u8) void {
    const run = b.addRunArtifact(image);
    run.setCwd(b.path(""));
    run.addArgs(&.{ "fetch-base", "--cache", cache, "--root", "." });
    run.has_side_effects = true;
    passes(run, "image: base: ");
    const stem = pin.image.name[0 .. pin.image.name.len - ".iso".len];
    paths.base = b.fmt("{s}/fetch/{s}/{s}", .{ cache, stem, pin.image.name });
    paths.base_step = &run.step;
}

/// 09-testing sec. 3, speed: a tool's output is captured, not inherited (no other step runs
/// while one holds the terminal); a step passes on status 0 and the tool's success line.
fn passes(run: *std.Build.Step.Run, line: []const u8) void {
    run.expectStdOutMatch(line);
}
