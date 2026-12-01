// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The package and repository steps of `build.zig` (08-pipeline sec. 3, PB-01, PB-04,
//! RP-05, RP-06): the Zethro packages, the `zethro-keyring` of the release key and of the
//! per-build test key, and the repository of each. Options are read in `build.zig` and given
//! here as values (STYLE B19, deviation of D07.1: `build.zig` is at its CS-04 limit).

const std = @import("std");
const Step = std.Build.Step;

/// The Zethro packages and the `pkg` step that writes them.
pub const Pkg = struct {
    step: *Step,
    /// The tool packages alone, and the theme package alone: an image waits for what it carries.
    tools: *Step,
    theme_step: *Step,
    /// The theme run, which also writes the installer skin (04 BT-01).
    skin_step: *Step,
    /// The installer's tool `zethro-di` (03-installer IN-11), set after `pkgRun`.
    di: ?*Step.Compile = null,
    version: []const u8,
    /// The `pkg` tool and the binaries it packs, for the test version of RP-07.
    tool: *Step.Compile,
    exes: [4]*Step.Compile,
    /// 08-pipeline RP-10: `zethro-verify`, also run by `release-verify`.
    verify: *Step.Compile,
    /// RP-02: the keyring of the release key (with -Drelease-key) and of the test key.
    release_keyring: ?*Step = null,
    test_keyring: ?*Step = null,
};

pub const test_key = "test-signing-key";
pub const public_name = "zethro-archive-keyring.pgp";

/// RP-04: `conf/repo.zon`, the repository's address and the release key's fingerprint.
pub const RepoConf = struct { url: []const u8, key: []const u8 };

/// The repository's root as an absolute path, for the paths QEMU and apt take whole.
pub fn root(b: *std.Build) []const u8 {
    const rel = b.root.toString(b.allocator) catch @panic("out of memory");
    const dir = if (rel.len == 0) "." else rel;
    return std.Io.Dir.cwd().realPathFileAlloc(b.graph.io, dir, b.allocator) catch |err|
        std.debug.panic("the build root {s}: {t}", .{ dir, err });
}

/// `sub` below the repository's root, absolute.
pub fn fromRoot(b: *std.Build, sub: []const u8) []const u8 {
    return b.fmt("{s}/{s}", .{ root(b), sub });
}

/// The file `pkg` writes for the package `name`.
pub fn deb(b: *std.Build, p: Pkg, name: []const u8, arch: []const u8) []const u8 {
    return b.fmt("zig-out/pkg/{s}_{s}_{s}.deb", .{ name, p.version, arch });
}

/// The keyring of the test key, apart from the release one.
pub fn testKeyringDeb(b: *std.Build, p: Pkg) []const u8 {
    return b.fmt("zig-out/test-pkg/zethro-keyring_{s}_all.deb", .{p.version});
}

/// `zig build pkg`: the Zethro packages at the manifest version, under `zig-out/pkg`.
pub fn pkgRun(
    b: *std.Build,
    tool: *Step.Compile,
    setup: *Step.Compile,
    doctor: *Step.Compile,
    update: *Step.Compile,
    verify: *Step.Compile,
    theme: *Step,
    version: []const u8,
) Pkg {
    const step = b.step("pkg", "The Debian packages");
    const tools = b.step("pkg-tools", "The packages of zethro-setup and zethro-doctor");
    var p: Pkg = .{
        .step = step,
        .tools = tools,
        .theme_step = undefined,
        .skin_step = theme,
        .version = version,
        .tool = tool,
        .exes = .{ setup, doctor, update, verify },
        .verify = verify,
    };
    for (p.exes) |exe| {
        const run = pkgCall(b, tool, exe.name, version, "zig-out/pkg", &.{"--exe"});
        run.addArtifactArg(exe);
        tools.dependOn(&run.step);
    }
    // 05 DV-01: the examples, files of the repository only; 05 DV-06: the documents.
    tools.dependOn(&pkgCall(b, tool, "zethro-examples", version, "zig-out/pkg", &.{}).step);
    tools.dependOn(&pkgCall(b, tool, "zethro-doc", version, "zig-out/pkg", &.{}).step);
    // 04 TH-01: the theme package from the tree of `zig build theme`.
    const tree = &.{ "--tree", "zig-out/theme" };
    const run = pkgCall(b, tool, "zethro-theme", version, "zig-out/pkg", tree);
    run.step.dependOn(theme);
    step.dependOn(tools);
    step.dependOn(&run.step);
    p.theme_step = &run.step;
    return p;
}

/// One run of `pkg` for the package `name` into `out`, which must report its file; `extra`
/// comes last. PB-01: the tool reads the commit date itself when it runs.
pub fn pkgCall(
    b: *std.Build,
    tool: *Step.Compile,
    name: []const u8,
    version: []const u8,
    out: []const u8,
    extra: []const []const u8,
) *Step.Run {
    const run = b.addRunArtifact(tool);
    run.setCwd(b.path(""));
    run.addArgs(&.{ "--name", name, "--root", ".", "--version", version, "--out", out });
    run.addArgs(extra);
    run.has_side_effects = true;
    var arch: []const u8 = "amd64";
    for ([_][]const u8{ "-theme", "-examples", "-keyring", "-doc" }) |s| {
        if (std.mem.endsWith(u8, name, s)) arch = "all";
    }
    run.expectStdOutMatch(b.fmt("pkg: {s}/{s}_{s}_{s}.deb\n", .{ out, name, version, arch }));
    return run;
}

/// RP-07: the tree's packages at the test version `<version>+t1` in `zig-out/test-next`, the
/// keyring of the test key among them, for the update cell (09-testing MX-10).
fn testNext(b: *std.Build, p: Pkg, cache: []const u8, url: []const u8) *Step {
    // One for each test repository, the nightly's and the release's (08-pipeline RL-04).
    const name = if (b.top_level_steps.contains("test-next")) "release-test-next" else "test-next";
    const step = b.step(name, "The packages at the test version of the update cell");
    const version = b.fmt("{s}+t1", .{p.version});
    const out = "zig-out/test-next";
    for (p.exes) |exe| {
        const run = pkgCall(b, p.tool, exe.name, version, out, &.{"--exe"});
        run.addArtifactArg(exe);
        step.dependOn(&run.step);
    }
    step.dependOn(&pkgCall(b, p.tool, "zethro-examples", version, out, &.{}).step);
    step.dependOn(&pkgCall(b, p.tool, "zethro-doc", version, out, &.{}).step);
    const theme = pkgCall(b, p.tool, "zethro-theme", version, out, &.{ "--tree", "zig-out/theme" });
    theme.step.dependOn(p.skin_step);
    step.dependOn(&theme.step);
    const public = b.fmt("{s}/{s}/{s}", .{ cache, test_key, public_name });
    const key_args = &.{ "--key", public, "--url", url };
    const keyring = pkgCall(b, p.tool, "zethro-keyring", version, out, key_args);
    keyring.step.dependOn(p.test_keyring.?);
    step.dependOn(&keyring.step);
    return step;
}

pub fn repoCall(
    b: *std.Build,
    tool: *Step.Compile,
    argv: []const []const u8,
    line: []const u8,
) *Step.Run {
    const run = b.addRunArtifact(tool);
    run.setCwd(b.path(""));
    run.addArgs(argv);
    run.has_side_effects = true;
    run.expectStdOutMatch(line);
    return run;
}

/// PB-04, RP-02: with -Drelease-key, its public half checked against the pin and turned into
/// the binary keyring, and its `zethro-keyring` in `zig-out/pkg`; with -Dcache the per-build
/// test key in `<cache>/test-signing-key` and its keyring in `zig-out/test-pkg`. Each
/// keyring's source names the address of `conf.url` (RP-04).
pub fn keyrings(
    b: *std.Build,
    p: *Pkg,
    tools: struct { *Step.Compile, *Step.Compile },
    cache: ?[]const u8,
    release_key: ?[]const u8,
    conf: RepoConf,
) void {
    const pkg_tool, const repo_tool = tools;
    if (release_key) |k| {
        const public = "zig-out/keyring/" ++ public_name;
        const work = fromRoot(b, "zig-out/keyring/gnupg");
        const argv = &.{
            "import", "--key", k,       "--fingerprint", conf.key,
            "--work", work,    "--out", public,
        };
        const import_run = repoCall(b, repo_tool, argv, "repo: release key ");
        const extra = &.{ "--key", public, "--url", conf.url };
        const run = pkgCall(b, pkg_tool, "zethro-keyring", p.version, "zig-out/pkg", extra);
        run.step.dependOn(&import_run.step);
        p.step.dependOn(&run.step);
        p.release_keyring = &run.step;
    }
    if (cache) |c| {
        const dir = b.fmt("{s}/{s}", .{ c, test_key });
        const key_run = repoCall(b, repo_tool, &.{ "key", "--dir", dir }, "repo: key ");
        const public = b.fmt("{s}/{s}", .{ dir, public_name });
        const extra = &.{ "--key", public, "--url", conf.url };
        const run = pkgCall(b, pkg_tool, "zethro-keyring", p.version, "zig-out/test-pkg", extra);
        run.step.dependOn(&key_run.step);
        p.test_keyring = &run.step;
    }
}

/// RP-05: a repository of the packages of `zig-out/pkg` and the keyring `keyring_deb` at
/// `out`, signed with the key in `key_dir`; without one, unsigned (RL-11).
pub fn repoBuild(
    b: *std.Build,
    tool: *Step.Compile,
    p: Pkg,
    key_dir: ?[]const u8,
    keyring_deb: []const u8,
    out: []const u8,
) *Step.Run {
    const run = repoCall(b, tool, &.{
        "build",     "--pkg-dir", "zig-out/pkg", "--keyring", keyring_deb,
        "--version", p.version,   "--out",       out,
    }, b.fmt("repo: {s}\n", .{out}));
    if (key_dir) |k| run.addArgs(&.{ "--key-dir", k });
    run.step.dependOn(p.tools);
    run.step.dependOn(p.theme_step);
    return run;
}

/// `zig build repo`: the release repository in `zig-out/repo`, unsigned until the release
/// adopts the project owner's `InRelease` (RL-12); only with -Drelease-key (PB-04).
/// RP-03: with `published`, the repository's document root, the index also names the packages
/// of the releases published there, so an undo finds the version it goes back to.
pub fn releaseRepo(
    b: *std.Build,
    tool: *Step.Compile,
    p: Pkg,
    release_key: ?[]const u8,
    published: ?[]const u8,
) *Step {
    if (release_key == null)
        return &b.addFail("repo not built: give -Drelease-key=<public key> (PB-04)").step;
    const run = repoBuild(b, tool, p, null, deb(b, p, "zethro-keyring", "all"), "zig-out/repo");
    if (published) |dir| run.addArgs(&.{ "--extra-dir", b.fmt("{s}/pool", .{dir}) });
    run.step.dependOn(p.release_keyring.?);
    return &run.step;
}

/// RP-05, RP-06: the test repository in `zig-out/test-repo`, signed with the test key, and
/// apt-get on the build machine accepting it with that key and refusing it with another.
pub const TestRepo = struct { repo: *Step, verify: *Step };

pub fn testRepo(
    b: *std.Build,
    tool: *Step.Compile,
    p: Pkg,
    cache: []const u8,
    url: []const u8,
) TestRepo {
    const dir = b.fmt("{s}/{s}", .{ cache, test_key });
    const run = repoBuild(b, tool, p, dir, testKeyringDeb(b, p), "zig-out/test-repo");
    run.step.dependOn(p.test_keyring.?);
    // RP-07: the test version beside the manifest's, for the update cell.
    run.addArgs(&.{ "--extra-dir", "zig-out/test-next" });
    run.step.dependOn(testNext(b, p, cache, url));
    const user = b.graph.environ_map.get("USER") orelse "nobody";
    const repo_dir = fromRoot(b, "zig-out/test-repo");
    const keyring = b.fmt("{s}/{s}", .{ dir, public_name });
    const work = b.fmt("{s}/repo-check", .{cache});
    const verify = repoCall(b, tool, &.{
        "verify", "--repo", repo_dir, "--keyring", keyring, "--work", work, "--user", user,
    }, "repo: verified: accepted with its key, refused with another\n");
    verify.step.dependOn(&run.step);
    return .{ .repo = &run.step, .verify = &verify.step };
}
