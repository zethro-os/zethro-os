// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The release steps of `build.zig` (08-pipeline sec. 6, RL-01 to RL-12): `point-release`,
//! `release` up to the signing request, `release-adopt`, `publish` and `release-verify`,
//! each a run of the `release` tool. Options are
//! read in `build.zig` and given here as values (STYLE B19).

const std = @import("std");
const Step = std.Build.Step;
const bm = @import("build_matrix.zig");
const pkgs = @import("build_pkg.zig");
const cells = @import("tools/cells.zig");

pub const Ctx = struct {
    b: *std.Build,
    release: *Step.Compile,
    /// RP-10: `zethro-verify`, published beside the images (D10.14).
    verifier: *Step.Compile,
    site: *Step.Compile,
    repo_tool: *Step.Compile,
    /// The version of `build.zig.zon`, `X.Y.Z`; the tag is `v` and it (RL-04).
    full_version: []const u8,
    url: []const u8,
    /// RP-04: the release key's fingerprint.
    pin: []const u8,
    cache: ?[]const u8,
    release_key: ?[]const u8,
    handover: ?[]const u8,
    signed: ?[]const u8,
    commit: bool,
    push: bool,
    publish: ?[]const u8,
    verify_url: ?[]const u8,
};

fn tool(c: Ctx, argv: []const []const u8, line: []const u8) *Step.Run {
    const run = c.b.addRunArtifact(c.release);
    run.setCwd(c.b.path(""));
    run.addArgs(argv);
    run.has_side_effects = true;
    run.expectStdOutMatch(line);
    return run;
}

fn user(b: *std.Build) []const u8 {
    return b.graph.environ_map.get("USER") orelse "nobody";
}

fn failed(b: *std.Build, step: *Step, why: []const u8) void {
    step.dependOn(&b.addFail(why).step);
}

/// RL-01 to RL-03: `zig build point-release -Dcache=<dir> [-Dcommit=true]`.
fn point(c: Ctx) void {
    const b = c.b;
    const step = b.step("point-release", "Pin a newer Debian point release (08-pipeline RL-01)");
    const cache = c.cache orelse return failed(b, step, "point-release: give -Dcache=<dir>");
    const run = tool(
        c,
        &.{ "point", "--root", ".", "--cache", cache, "--user", user(b) },
        "point-release: ",
    );
    run.addArgs(&.{ "--commit", if (c.commit) "yes" else "no" });
    run.addArgs(&.{ "--push", if (c.push) "yes" else "no" });
    step.dependOn(&run.step);
}

/// RL-04 to RL-06, RL-11: `zig build release -Dcache=<dir> -Drelease-key=<file>
/// -Dhandover=<dir>` at the tag, up to the signing request.
fn release(c: Ctx, mc: *bm.Ctx) void {
    const b = c.b;
    const step = b.step("release", "The release at its tag, staged in zig-out/release (RL-04)");
    const cache = c.cache orelse return failed(b, step, "release: give -Dcache=<dir>");
    if (c.release_key == null)
        return failed(b, step, "release not built: give -Drelease-key=<public key> (PB-04)");
    const handover = c.handover orelse
        return failed(b, step, "release not built: give -Dhandover=<dir> (RL-11)");
    const check = tool(c, &.{ "check", "--root", ".", "--version", c.full_version }, "release: v");
    // RL-04: no image, repository or cell before the tag check passed.
    var rc = mc.*;
    rc.gate = &check.step;
    rc.images = @splat(null);
    rc.test_repo = null;
    const matrix = bm.report(&rc, cache, b.step("release-cells", "The release's matrix (RL-05)"));
    const repo = pkgs.releaseRepo(b, c.repo_tool, mc.pkg, c.release_key, c.publish);
    repo.dependOn(&check.step);
    const keyring = "zig-out/keyring/" ++ pkgs.public_name;
    const stage = b.addRunArtifact(c.release);
    stage.setCwd(b.path(""));
    stage.addArgs(
        &.{ "stage", "--version", c.full_version, "--key", keyring, "--repo", "zig-out/repo" },
    );
    for ([_]cells.Edition{ .server, .desktop }) |e| {
        stage.addArgs(
            &.{ b.fmt("--{t}", .{e}), b.fmt("{s}/{s}", .{ cache, bm.isoName(&rc, e, null) }) },
        );
        stage.step.dependOn(bm.imageRun(&rc, e, null));
    }
    stage.addArg("--verifier");
    stage.addArtifactArg(c.verifier);
    stage.addArgs(&.{ "--out", "zig-out/release" });
    stage.expectStdOutMatch("release: ");
    stage.has_side_effects = true;
    stage.step.dependOn(repo);
    stage.step.dependOn(matrix);
    // RL-05: the site with the release's sums, below the staged release.
    const site = b.addRunArtifact(c.site);
    site.setCwd(b.path(""));
    site.addArgs(&.{ "--root", ".", "--out", "zig-out/release/site", "--version", mc.version });
    site.addArgs(&.{ "--release", c.full_version, "--repo", c.url });
    site.addArgs(
        &.{ "--sums", b.fmt("zig-out/release/repo/images/{s}/SHA256SUMS", .{c.full_version}) },
    );
    site.has_side_effects = true;
    site.expectStdOutMatch("site: ");
    site.step.dependOn(&stage.step);
    // RL-06, RL-11: the request; its line, where the signatures are awaited, shows.
    const request = b.addRunArtifact(c.release);
    request.setCwd(b.path(""));
    request.addArgs(&.{
        "request",      "--root",        ".",      "--stage",
        stageDir(b),    "--handover",    handover, "--version",
        c.full_version, "--fingerprint", c.pin,
    });
    request.stdio = .inherit;
    request.has_side_effects = true;
    request.step.dependOn(&site.step);
    step.dependOn(&request.step);
}

fn stageDir(b: *std.Build) []const u8 {
    return pkgs.fromRoot(b, "zig-out/release");
}

/// RL-12: `zig build release-adopt -Dsigned=<dir>`, in the clone that staged the release.
fn adoptStep(c: Ctx) void {
    const b = c.b;
    const step = b.step("release-adopt", "The owner's signatures into the staged release (RL-12)");
    const signed = c.signed orelse return failed(b, step, "release-adopt: give -Dsigned=<dir>");
    const run = b.addRunArtifact(c.release);
    run.setCwd(b.path(""));
    run.addArgs(&.{ "adopt", "--stage", stageDir(b), "--signed", signed });
    run.addArgs(&.{ "--version", c.full_version, "--fingerprint", c.pin });
    run.addArgs(&.{ "--work", pkgs.fromRoot(b, "zig-out/release-adopt") });
    run.stdio = .inherit;
    run.has_side_effects = true;
    step.dependOn(&run.step);
}

/// RL-07: `zig build publish -Dpublish=<dir>`.
fn publishStep(c: Ctx) void {
    const b = c.b;
    const step = b.step("publish", "The staged release into the repository's root (RL-07)");
    const to = c.publish orelse return failed(b, step, "publish: give -Dpublish=<dir>");
    step.dependOn(
        &tool(c, &.{ "publish", "--from", "zig-out/release", "--to", to }, "publish: ").step,
    );
}

/// RL-08: `zig build release-verify -Durl=<address>`.
fn verifyStep(c: Ctx) void {
    const b = c.b;
    const step = b.step("release-verify", "The published release as a user sees it (RL-08)");
    const url = c.verify_url orelse return failed(b, step, "release-verify: give -Durl=<address>");
    const run = tool(c, &.{
        "verify",               "--url",                  url,      "--version", c.full_version,
        "--work",               "zig-out/release-verify", "--user", user(b),     "--site",
        "zig-out/release/site", "--pin",                  c.pin,
    }, "release-verify: ");
    step.dependOn(&run.step);
}

pub fn steps(c: Ctx, mc: *bm.Ctx) void {
    point(c);
    release(c, mc);
    adoptStep(c);
    publishStep(c);
    verifyStep(c);
}
