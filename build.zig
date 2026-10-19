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
    "lint", "matrix", "image", "setup", "pkg", "doctor", "coverage", "theme_gen", "raster",
};

const Edition = enum { server, desktop };

/// The quick matrix of 09-testing sec. 2 as decided for D01.2: server, plain disk, DHCP.
const Cell = struct {
    name: []const u8,
    edition: Edition,
    firmware: []const u8,
    cpus: []const u8,
    memory: []const u8,
    port: []const u8,
    timeout: []const u8,
};

/// 09-testing sec. 2 from D03.1: UEFI server, 2 GiB; BIOS desktop, 8 GiB, which installs and
/// settles longer; 8 CPUs each from the runner speed task; SSH on two loopback ports.
const quick_cells = [_]Cell{
    .{
        .name = "uefi-server-fresh",
        .edition = .server,
        .firmware = "uefi",
        .cpus = "8",
        .memory = "2048",
        .port = "10022",
        .timeout = "900",
    },
    .{
        .name = "bios-desktop-fresh",
        .edition = .desktop,
        .firmware = "bios",
        .cpus = "8",
        .memory = "8192",
        .port = "10023",
        .timeout = "1800",
    },
};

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
    // 03-installer ST-08: the tool and its package (08-pipeline sec. 3).
    const setup = b.addExecutable(.{
        .name = "zethro-setup",
        .root_module = module(b, "setup", target, optimize),
    });
    // 09-testing sec. 5: the doctor and its package.
    const doctor = b.addExecutable(.{
        .name = "zethro-doctor",
        .root_module = module(b, "doctor", target, optimize),
    });
    const tools_step = b.step("tools", "The Zethro tools");
    tools_step.dependOn(&b.addInstallArtifact(setup, .{}).step);
    tools_step.dependOn(&b.addInstallArtifact(doctor, .{}).step);
    const pkg = pkgRun(b, addTool(b, "pkg", target, optimize), setup, doctor);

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

fn testStep(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step {
    const test_step = b.step("test", "Unit tests of the tools");
    for (test_roots) |name| {
        const m = if (std.mem.eql(u8, name, "raster"))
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
    const fmt = b.addFmt(.{ .paths = &.{ b.path("build.zig"), b.path("tools") }, .check = true });
    lint_step.dependOn(&fmt.step);
    // IN-04: the preseed files validated by their consumer.
    for ([_][]const u8{ "conf/preseed/zethro.cfg", "conf/preseed/test.cfg" }) |cfg| {
        const checkonly = b.addSystemCommand(&.{ "debconf-set-selections", "--checkonly" });
        checkonly.addFileArg(b.path(cfg));
        lint_step.dependOn(&checkonly.step);
    }
    return lint_step;
}

const embedded = [_][2][]const u8{
    .{ "list_server", "conf/packages/server.list" },
    .{ "list_server_only", "conf/packages/server-only.list" },
    .{ "list_desktop", "conf/packages/desktop.list" },
    .{ "list_uefi", "conf/packages/uefi.list" },
    .{ "list_bios", "conf/packages/bios.list" },
    .{ "conf_apt_recommends", "conf/apt/50-zethro-recommends.conf" },
    .{ "conf_netplan", "conf/netplan/zethro.yaml" },
    .{ "conf_resolved", "conf/resolved.conf" },
    .{ "conf_sshd", "conf/ssh/10-zethro.conf" },
    .{ "conf_ssh_client", "conf/ssh/10-zethro-client.conf" },
    .{ "conf_upstream", "conf/upstream.zon" },
    .{ "conf_zsh_loader", "conf/shell/zethro.zsh" },
    .{ "conf_zsh_shell", "conf/shell/zethro-10-shell.zsh" },
    .{ "conf_zsh_aliases", "conf/shell/zethro-20-aliases.zsh" },
    .{ "conf_zsh_prompt", "conf/shell/zethro-30-prompt.zsh" },
    .{ "conf_zsh_login", "conf/shell/zethro-40-login.zsh" },
    .{ "conf_zsh_highlighting", "conf/shell/zethro-90-highlighting.zsh" },
    .{ "conf_zsh_skel", "conf/shell/skel-zshrc.zsh" },
    .{ "conf_starship", "conf/shell/starship.toml" },
    .{ "conf_nftables", "conf/nftables.conf" },
    .{ "conf_nftables_dropin", "conf/systemd/nftables-zethro.conf" },
    .{ "conf_unattended", "conf/unattended-upgrades/52-zethro-unattended-upgrades.conf" },
    .{ "conf_needrestart", "conf/unattended-upgrades/50-zethro-needrestart.conf" },
    .{ "conf_xfce_panel", "conf/xfce/panel-default.xml" },
    .{ "conf_xfce_xfwm4", "conf/xfce/xfwm4.xml" },
    .{ "conf_xfce_shortcuts", "conf/xfce/xfce4-keyboard-shortcuts.xml" },
    .{ "conf_xfce_desktop", "conf/xfce/xfce4-desktop.xml" },
    .{ "conf_xfce_xsession", "conf/xsession/56zethro-xdg.sh" },
    .{ "conf_lightdm", "conf/lightdm/50-zethro.conf" },
    .{ "theme_design", "theme/design.zon" },
    .{ "theme_terminal", "theme/terminal.zon" },
};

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
    // IN-01: the recipe under test is the repository's own file.
    m.addAnonymousImport(
        "partman_recipe",
        .{ .root_source_file = b.path("conf/preseed/partman.recipe") },
    );
    // 03-installer ST-08, ST-09: the lists and managed files compiled into zethro-setup.
    for (embedded) |e| m.addAnonymousImport(e[0], .{ .root_source_file = b.path(e[1]) });
    return m;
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
const Pkg = struct { step: *std.Build.Step, setup: []const u8, doctor: []const u8 };

/// `zig build pkg`: `zethro-setup` and `zethro-doctor` at the manifest version, under
/// `zig-out/pkg`.
fn pkgRun(
    b: *std.Build,
    tool: *std.Build.Step.Compile,
    setup: *std.Build.Step.Compile,
    doctor: *std.Build.Step.Compile,
) Pkg {
    const step = b.step("pkg", "The Debian packages");
    for ([_]*std.Build.Step.Compile{ setup, doctor }) |exe| {
        const run = b.addRunArtifact(tool);
        run.setCwd(b.path(""));
        run.addArgs(&.{ "--name", exe.name, "--exe" });
        run.addArtifactArg(exe);
        run.addArgs(&.{ "--root", ".", "--version", manifest.version, "--out", "zig-out/pkg" });
        run.has_side_effects = true;
        passes(run, b.fmt("pkg: zig-out/pkg/{s}_{s}_amd64.deb\n", .{ exe.name, manifest.version }));
        step.dependOn(&run.step);
    }
    return .{
        .step = step,
        .setup = b.fmt("zig-out/pkg/zethro-setup_{s}_amd64.deb", .{manifest.version}),
        .doctor = b.fmt("zig-out/pkg/zethro-doctor_{s}_amd64.deb", .{manifest.version}),
    };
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
    run.addArgs(&.{
        "--base",    base_iso,   "--sha256",  pin.image.sha256,
        "--cache",   cache,      "--edition", @tagName(e),
        "--version", version,    "--variant", variant,
        "--root",    ".",        "--setup",   pkg.setup,
        "--doctor",  pkg.doctor,
    });
    run.has_side_effects = true;
    const suffix = if (std.mem.eql(u8, variant, "test")) "-test" else "";
    passes(run, b.fmt(
        "image: {s}/zethro-os-{s}-{t}-amd64{s}.iso\n",
        .{ cache, version, e, suffix },
    ));
    run.step.dependOn(pkg.step);
    return &run.step;
}

/// The quick matrix of 09-testing sec. 2: both test images at once, each cell as soon as its
/// image is built (sec. 3, speed). Without -Dbase and -Dcache the step fails as not run
/// (docs/PROCESS.md rule 11).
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
    // One test image per edition, side by side: each fetch into the shared pool cache writes
    // its own part file (image_pool.partPath), and each image has its own stage tree and key.
    const server = imageRun(b, image, paths, .server, "test", pkg);
    const desktop = imageRun(b, image, paths, .desktop, "test", pkg);
    // 09-testing MX-03: the cells' disks on a tmpfs.
    const run_dir = paths.run orelse b.fmt("{s}/run", .{cache});
    const step = b.step("quick-matrix", "The quick matrix cells");
    for (quick_cells) |c| {
        const iso = b.fmt("{s}/zethro-os-{s}-{t}-amd64-test.iso", .{ cache, version, c.edition });
        const key = b.fmt("{s}/test-key-{t}/id_ed25519", .{ cache, c.edition });
        const run = b.addRunArtifact(matrix);
        run.setCwd(b.path(""));
        run.addArgs(&.{
            "--cell",     c.name,         "--expect", b.fmt("tests/matrix/{s}.expect", .{c.name}),
            "--image",    iso,            "--sums",   b.fmt("{s}.sha256", .{iso}),
            "--firmware", c.firmware,     "--cpus",   c.cpus,
            "--memory",   c.memory,       "--disk",   "16",
            "--out",      "zig-out/test", "--key",    key,
            "--timeout",  c.timeout,      "--port",   c.port,
            "--user",     "tester",       "--run",    run_dir,
        });
        run.has_side_effects = true;
        passes(run, b.fmt("ok   {s} ", .{c.name}));
        run.step.dependOn(if (c.edition == .server) server else desktop);
        step.dependOn(&run.step);
    }
    return step;
}

/// 09-testing sec. 3, speed: a tool's output is captured, not inherited, since the build
/// runner lets no other step run while a step holds the terminal. The step passes on exit
/// status 0 and the tool's own success line; otherwise Zig prints the whole output.
fn passes(run: *std.Build.Step.Run, line: []const u8) void {
    run.expectStdOutMatch(line);
}

fn stub(b: *std.Build, name: []const u8, what: []const u8, increment: []const u8) void {
    const msg = b.fmt(
        "zig build {s}: not implemented; arrives in {s} (docs/execution_plan.md)",
        .{ name, increment },
    );
    b.step(name, what).dependOn(&b.addFail(msg).step);
}
