// SPDX-License-Identifier: BSD-2-Clause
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
    /// PB-01: the commit date, `SOURCE_DATE_EPOCH` of every package and image.
    epoch: []const u8,
    /// RP-02: the keyring of the release key (with -Dsigning-key) and of the test key.
    release_keyring: ?*Step = null,
    test_keyring: ?*Step = null,
};

pub const test_key = "test-signing-key";
pub const public_name = "zethro-archive-keyring.pgp";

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

/// PB-01: the commit date of `HEAD`, in seconds since the epoch.
pub fn commitDate(b: *std.Build) []const u8 {
    const out = b.run(&.{ "git", "-C", root(b), "log", "-1", "--format=%ct" });
    return std.mem.trimEnd(u8, out, "\n");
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
        .epoch = commitDate(b),
    };
    for ([_]*Step.Compile{ setup, doctor }) |exe| {
        const run = pkgCall(b, p, tool, exe.name, "zig-out/pkg", &.{"--exe"});
        run.addArtifactArg(exe);
        tools.dependOn(&run.step);
    }
    // 05 DV-01: the examples, files of the repository only.
    tools.dependOn(&pkgCall(b, p, tool, "zethro-examples", "zig-out/pkg", &.{}).step);
    // 04 TH-01: the theme package from the tree of `zig build theme`.
    const run = pkgCall(b, p, tool, "zethro-theme", "zig-out/pkg", &.{ "--tree", "zig-out/theme" });
    run.step.dependOn(theme);
    step.dependOn(tools);
    step.dependOn(&run.step);
    p.theme_step = &run.step;
    return p;
}

/// One run of `pkg` for the package `name` into `out`, which must report its file; `extra`
/// comes last. PB-01: `dpkg-deb` takes its times from `SOURCE_DATE_EPOCH`.
fn pkgCall(
    b: *std.Build,
    p: Pkg,
    tool: *Step.Compile,
    name: []const u8,
    out: []const u8,
    extra: []const []const u8,
) *Step.Run {
    const run = b.addRunArtifact(tool);
    run.setCwd(b.path(""));
    run.setEnvironmentVariable("SOURCE_DATE_EPOCH", p.epoch);
    run.addArgs(&.{ "--name", name, "--root", ".", "--version", p.version, "--out", out });
    run.addArgs(extra);
    run.has_side_effects = true;
    const binary = std.mem.eql(u8, name, "zethro-setup") or std.mem.eql(u8, name, "zethro-doctor");
    const arch = if (binary) "amd64" else "all";
    run.expectStdOutMatch(b.fmt("pkg: {s}/{s}_{s}_{s}.deb\n", .{ out, name, p.version, arch }));
    return run;
}

fn repoCall(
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

/// PB-04, RP-02: the keyring of the release key in `zig-out/pkg` with -Dsigning-key, and with
/// -Dcache the per-build test key in `<cache>/test-signing-key` and its keyring in
/// `zig-out/test-pkg`. Each keyring's source names `url` (RP-04).
pub fn keyrings(
    b: *std.Build,
    p: *Pkg,
    pkg_tool: *Step.Compile,
    repo_tool: *Step.Compile,
    cache: ?[]const u8,
    signing_key: ?[]const u8,
    url: []const u8,
) void {
    if (signing_key) |k| {
        const public = "zig-out/keyring/" ++ public_name;
        const argv = &.{ "pubkey", "--key-dir", k, "--out", public };
        const export_run = repoCall(b, repo_tool, argv, "repo: public key ");
        const extra = &.{ "--key", public, "--url", url };
        const run = pkgCall(b, p.*, pkg_tool, "zethro-keyring", "zig-out/pkg", extra);
        run.step.dependOn(&export_run.step);
        p.step.dependOn(&run.step);
        p.release_keyring = &run.step;
    }
    if (cache) |c| {
        const dir = b.fmt("{s}/{s}", .{ c, test_key });
        const key_run = repoCall(b, repo_tool, &.{ "key", "--dir", dir }, "repo: key ");
        const public = b.fmt("{s}/{s}", .{ dir, public_name });
        const extra = &.{ "--key", public, "--url", url };
        const run = pkgCall(b, p.*, pkg_tool, "zethro-keyring", "zig-out/test-pkg", extra);
        run.step.dependOn(&key_run.step);
        p.test_keyring = &run.step;
    }
}

/// RP-05: a repository of the packages of `zig-out/pkg` and the keyring `keyring_deb`,
/// signed with the key in `key_dir`, at `out`.
fn repoBuild(
    b: *std.Build,
    tool: *Step.Compile,
    p: Pkg,
    key_dir: []const u8,
    keyring_deb: []const u8,
    out: []const u8,
) *Step.Run {
    const run = repoCall(b, tool, &.{
        "build",     "--key-dir", key_dir,   "--pkg-dir", "zig-out/pkg", "--keyring", keyring_deb,
        "--version", p.version,   "--epoch", p.epoch,     "--out",       out,
    }, b.fmt("repo: {s}\n", .{out}));
    run.step.dependOn(p.tools);
    run.step.dependOn(p.theme_step);
    return run;
}

/// `zig build repo`: the release repository in `zig-out/repo`; only with -Dsigning-key (PB-04).
pub fn releaseRepo(b: *std.Build, tool: *Step.Compile, p: Pkg, signing_key: ?[]const u8) *Step {
    const k = signing_key orelse
        return &b.addFail("repo not built: give -Dsigning-key=<GnuPG home> (PB-04)").step;
    const run = repoBuild(b, tool, p, k, deb(b, p, "zethro-keyring", "all"), "zig-out/repo");
    run.step.dependOn(p.release_keyring.?);
    return &run.step;
}

/// RP-05, RP-06: the test repository in `zig-out/test-repo`, signed with the test key, and
/// apt-get on the build machine accepting it with that key and refusing it with another.
pub const TestRepo = struct { repo: *Step, verify: *Step };

pub fn testRepo(b: *std.Build, tool: *Step.Compile, p: Pkg, cache: []const u8) TestRepo {
    const dir = b.fmt("{s}/{s}", .{ cache, test_key });
    const run = repoBuild(b, tool, p, dir, testKeyringDeb(b, p), "zig-out/test-repo");
    run.step.dependOn(p.test_keyring.?);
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
