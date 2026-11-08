// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The image and matrix steps of `build.zig` (08-pipeline sec. 2, 09-testing sec. 2 and 3,
//! MX-07 to MX-15): the product images, the test images by variant, the quick matrix of
//! `check`, the full matrix of `zig build matrix` with the previous release and the report.
//! Options are read in `build.zig` and given here as values (STYLE B19).

const std = @import("std");
const Step = std.Build.Step;
const pkgs = @import("build_pkg.zig");
const cells = @import("tools/cells.zig");
const previous_mod = @import("tools/previous.zig");
const Pkg = pkgs.Pkg;

/// The options of `build.zig` this file needs, read there.
pub const Paths = struct {
    base: ?[]const u8,
    cache: ?[]const u8,
    run: ?[]const u8,
    release_key: ?[]const u8 = null,
    base_step: ?*Step = null,
};

pub const Tools = struct {
    matrix: *Step.Compile,
    image: *Step.Compile,
    repo: *Step.Compile,
    serve: *Step.Compile,
    previous: *Step.Compile,
    pkg: *Step.Compile,
};

pub const Ctx = struct {
    b: *std.Build,
    t: Tools,
    paths: Paths,
    pkg: Pkg,
    /// `MAJOR.MINOR` of the images' names, and the base image's pinned digest.
    version: []const u8,
    base_sha256: []const u8,
    url: []const u8,
    /// MX-12: the previous release's tag, from `conf/matrix.zon`.
    previous_tag: []const u8,
    /// MX-13: each test image built once, by variant: server then desktop, as `cells.images`.
    images: [cells.images.len]?*Step = @splat(null),
    serve_install: ?*Step = null,
    test_repo: ?pkgs.TestRepo = null,
    /// 08-pipeline RL-04: a step every image, repository and cell waits for, or null.
    gate: ?*Step = null,
};

/// The test repository of RP-05 and RP-07 and its check, built once for both matrices.
fn testRepo(c: *Ctx, cache: []const u8) pkgs.TestRepo {
    if (c.test_repo == null) {
        c.test_repo = pkgs.testRepo(c.b, c.t.repo, c.pkg, cache, c.url);
        if (c.gate) |g| c.test_repo.?.repo.dependOn(g);
    }
    return c.test_repo.?;
}

const skin_dir = "zig-out/installer-skin";

/// One run of the image builder: the product image of `e`, or the test image `variant`.
pub fn imageRun(c: *Ctx, e: cells.Edition, variant: ?cells.Image) *Step {
    const b = c.b;
    const missing = "image not built: give -Dcache=<dir>";
    const base_iso = c.paths.base orelse return &b.addFail(missing).step;
    const cache = c.paths.cache orelse return &b.addFail(missing).step;
    // RP-02: the keyring of the image's key, the release key's on a product image (PB-04).
    const keyring_step = (if (variant != null) c.pkg.test_keyring else c.pkg.release_keyring) orelse
        return &b.addFail("image not built: give -Drelease-key=<public key> (PB-04)").step;
    const run = b.addRunArtifact(c.t.image);
    run.setCwd(b.path(""));
    if (c.paths.base_step) |s| run.step.dependOn(s);
    if (c.gate) |g| run.step.dependOn(g);
    const p = c.pkg;
    const keyring = if (variant != null)
        pkgs.testKeyringDeb(b, p)
    else
        pkgs.deb(b, p, "zethro-keyring", "all");
    run.addArgs(&.{
        "--base",    base_iso,
        "--sha256",  c.base_sha256,
        "--cache",   cache,
        "--edition", @tagName(e),
        "--version", c.version,
        "--variant", if (variant != null) "test" else "product",
        "--root",    ".",
        "--setup",   pkgs.deb(b, p, "zethro-setup", "amd64"),
        "--doctor",  pkgs.deb(b, p, "zethro-doctor", "amd64"),
        "--keyring", keyring,
        "--update",  pkgs.deb(b, p, "zethro-update", "amd64"),
        "--skin",    skin_dir,
    });
    run.addArgs(&.{ "--examples", pkgs.deb(b, p, "zethro-examples", "all") });
    // 05 DV-06: the documents on both editions.
    run.addArgs(&.{ "--docs", pkgs.deb(b, p, "zethro-doc", "all") });
    // 08 RP-10: the verifier on both editions.
    run.addArgs(&.{ "--verify", pkgs.deb(b, p, "zethro-verify", "amd64") });
    // MX-13: the test image's variant.
    if (variant) |v| run.addArgs(&.{
        "--encrypt", if (v.encrypted) "yes" else "no",
        "--network", if (v.static) "static" else "dhcp",
    });
    // MX-17: the options variant, a server test image's alone.
    if (variant) |v| if (v.options) run.addArgs(&.{ "--options", "yes" });
    run.addArg("--di");
    run.addArtifactArg(p.di.?);
    run.step.dependOn(p.tools);
    run.step.dependOn(keyring_step);
    run.step.dependOn(p.skin_step);
    if (e == .desktop) {
        run.addArgs(&.{ "--theme", pkgs.deb(b, p, "zethro-theme", "all") });
        run.step.dependOn(p.theme_step);
    }
    run.has_side_effects = true;
    run.expectStdOutMatch(b.fmt("image: {s}/{s}\n", .{ cache, isoName(c, e, variant) }));
    return &run.step;
}

pub fn isoName(c: *Ctx, e: cells.Edition, variant: ?cells.Image) []const u8 {
    const v = variant orelse return c.b.fmt("zethro-os-{s}-{t}-amd64.iso", .{ c.version, e });
    return c.b.fmt("zethro-os-{s}-{t}-amd64-test-{s}.iso", .{ c.version, e, v.variant() });
}

/// MX-13: the test image of `cell`'s variant, built once.
fn testImage(c: *Ctx, cell: cells.Cell) *Step {
    for (cells.images, 0..) |img, i| {
        if (!std.meta.eql(img, imageOf(cell))) continue;
        if (c.images[i] == null) c.images[i] = imageRun(c, img.edition, img);
        return c.images[i].?;
    }
    unreachable;
}

const CellFiles = struct { iso: []const u8, keys: []const u8 };

/// MX-12: a cell of the previous release takes that release's image and key.
fn cellFiles(c: *Ctx, cell: cells.Cell) CellFiles {
    const b = c.b;
    const cache = c.paths.cache.?;
    const prev = cell.path == .previous;
    const dir = if (prev) b.fmt("{s}/previous", .{cache}) else cache;
    // MX-13: from 0.8 the previous release's test images are per variant, as the fresh ones.
    const variants = prev and previous_mod.hasVariants(c.previous_tag);
    const iso = if (variants)
        b.fmt("{s}/zethro-os-{s}-{t}-amd64-test-{s}.iso", .{
            dir, previousVersion(c), cell.edition, cell.variant(),
        })
    else if (prev)
        b.fmt("{s}/zethro-os-{s}-{t}-amd64-test.iso", .{ dir, previousVersion(c), cell.edition })
    else
        b.fmt("{s}/{s}", .{ cache, isoName(c, cell.edition, imageOf(cell)) });
    const keys = if (variants)
        b.fmt("{s}/test-key-{t}-{s}", .{ dir, cell.edition, cell.variant() })
    else if (prev)
        b.fmt("{s}/test-key-{t}", .{ dir, cell.edition })
    else
        b.fmt("{s}/test-key-{t}-{s}", .{ cache, cell.edition, cell.variant() });
    return .{ .iso = iso, .keys = keys };
}

/// One cell's run: its image, key, passphrase and address, its repository and file server.
fn cellRun(c: *Ctx, cell: cells.Cell, index: usize, out: []const u8, repo: []const u8) *Step.Run {
    const b = c.b;
    const cache = c.paths.cache.?;
    var buf: [cells.max_name]u8 = undefined;
    const name = b.dupe(cell.name(&buf));
    const files = cellFiles(c, cell);
    const iso = files.iso;
    const keys = files.keys;
    const keeps = cell.path == .keep or cell.path == .hand or cell.path == .back;
    const timeout: []const u8 = switch (cell.path) {
        .fresh, .language => if (cell.edition == .desktop) "2400" else "1500",
        .previous, .update, .keep, .hand, .back => "2400",
        .screens, .custom => "900",
        .options => "2400",
    };
    const run = b.addRunArtifact(c.t.matrix);
    run.setCwd(b.path(""));
    if (c.gate) |g| run.step.dependOn(g);
    run.addArgs(&.{
        "--cell",     name,
        "--expect",   b.fmt("tests/matrix/{s}.expect", .{name}),
        "--image",    iso,
        "--sums",     b.fmt("{s}.sha256", .{iso}),
        "--firmware", @tagName(cell.firmware),
        "--cpus",     "4",
        "--memory",   b.fmt("{d}", .{cell.memoryMib()}),
        "--disk",     if (keeps) "40" else "16",
        "--out",      out,
        "--key",      b.fmt("{s}/id_ed25519", .{keys}),
        "--timeout",  timeout,
        "--port",     b.fmt("{d}", .{cells.port(index)}),
        "--user",     "tester",
        "--run",      c.paths.run orelse b.fmt("{s}/run", .{cache}),
        "--repo",     pkgs.fromRoot(b, repo),
        // 09-testing sec. 3, 08-pipeline RL-10: what `@VERSION@` stands for.
        "--version",  c.pkg.version,
        "--serve",    pkgs.fromRoot(b, "zig-out/bin/repo-serve"),
    });
    // IN-06: the passphrase kept beside the key; MX-08: the static address.
    if (cell.encrypted) run.addArgs(&.{ "--passphrase", b.fmt("{s}/passphrase", .{keys}) });
    if (cell.static) run.addArgs(&.{ "--guest", "10.0.2.20" });
    // MX-16: a second empty disk, so the installer lists two units.
    if (cell.path == .screens or cell.path == .custom) run.addArgs(&.{ "--disks", "2" });
    if (cell.path == .options) run.addArgs(&.{ "--usb", "xhci" });
    // MX-20: the first disk is made before the install, with other systems on it.
    if (keeps) run.addArgs(&.{ "--keep", "yes" });
    if (c.serve_install == null) c.serve_install = &b.addInstallArtifact(c.t.serve, .{}).step;
    run.step.dependOn(c.serve_install.?);
    run.has_side_effects = true;
    // MX-07: the build runner starts the cell only when its claim fits the build's memory.
    run.step.max_rss = cells.claimMib(cell) * 1024 * 1024;
    return run;
}

pub fn imageOf(cell: cells.Cell) cells.Image {
    return .{
        .edition = cell.edition,
        .encrypted = cell.encrypted,
        .static = cell.static,
        .options = cell.path == .options,
    };
}

fn previousVersion(c: *Ctx) []const u8 {
    const v = c.previous_tag[1..];
    return v[0..std.mem.lastIndexOfScalar(u8, v, '.').?];
}

/// MX-07: at most four cells at once; each further cell waits for the one four before it.
fn chain(step: *Step, runs: []const *Step.Run, run: *Step.Run) void {
    if (runs.len >= cells.at_once) run.step.dependOn(&runs[runs.len - cells.at_once].step);
    step.dependOn(&run.step);
}

/// The quick matrix of 09-testing sec. 2, in `check`: each cell fails the step on its own.
pub fn quick(c: *Ctx) *Step {
    const b = c.b;
    const cache = c.paths.cache orelse
        return &b.addFail("quick matrix not run: give -Dcache=<dir> (tests/matrix/README.md)").step;
    const test_repo = testRepo(c, cache);
    const step = b.step("quick-matrix", "The quick matrix cells");
    step.dependOn(test_repo.verify);
    var runs: [cells.quick.len]*Step.Run = undefined;
    for (cells.quick, 0..) |cell, i| {
        const run = cellRun(c, cell, i, "zig-out/test", "zig-out/test-repo");
        var buf: [cells.max_name]u8 = undefined;
        run.expectStdOutMatch(b.fmt("ok   {s} ", .{cell.name(&buf)}));
        run.step.dependOn(testImage(c, cell));
        run.step.dependOn(test_repo.repo);
        runs[i] = run;
        chain(step, runs[0..i], run);
    }
    return step;
}

/// MX-12: the previous release built from its tag, and its repository.
fn previous(c: *Ctx, cache: []const u8) *Step {
    const b = c.b;
    const run = b.addRunArtifact(c.t.previous);
    run.setCwd(b.path(""));
    if (c.gate) |g| run.step.dependOn(g);
    run.addArgs(&.{ "--root", pkgs.root(b), "--tag", c.previous_tag, "--cache", cache });
    run.addArgs(&.{ "--zig", b.graph.zig_exe, "--repo" });
    run.addArtifactArg(c.t.repo);
    // D10.15: the tree at its test version, which an update from the tag's release installs.
    run.addArgs(&.{ "--tree", c.pkg.version, "--next", "zig-out/test-next" });
    // The tag's build pins the published release key; its public half, given to the matrix.
    if (c.paths.release_key) |k| run.addArgs(&.{ "--release-key", k });
    run.step.dependOn(testRepo(c, cache).repo);
    run.has_side_effects = true;
    run.expectStdOutMatch(b.fmt("previous: {s}/previous\n", .{cache}));
    // MX-12: the packages the lists added come from the pool a test image's build fetched.
    run.step.dependOn(testImage(c, cells.full[0]));
    // The current keyring with the previous release's test key: the key stays (PB-04).
    const key = b.fmt("{s}/previous/test-signing-key/{s}", .{ cache, pkgs.public_name });
    const out = "zig-out/previous-pkg";
    const key_args = &.{ "--key", key, "--url", c.url };
    const keyring = pkgs.pkgCall(b, c.t.pkg, "zethro-keyring", c.pkg.version, out, key_args);
    keyring.step.dependOn(&run.step);
    // D10.15: the keyring at the test version too, of the previous release's key, beside the
    // tree's packages at that version in the previous repository's extra directory.
    const next_version = b.fmt("{s}+t1", .{c.pkg.version});
    const next_dir = b.fmt("{s}/previous/debs", .{cache});
    const keyring_next = pkgs.pkgCall(
        b,
        c.t.pkg,
        "zethro-keyring",
        next_version,
        next_dir,
        key_args,
    );
    keyring_next.step.dependOn(&run.step);
    const repo = pkgs.repoBuild(
        b,
        c.t.repo,
        c.pkg,
        b.fmt("{s}/previous/test-signing-key", .{cache}),
        b.fmt("zig-out/previous-pkg/zethro-keyring_{s}_all.deb", .{c.pkg.version}),
        "zig-out/previous-repo",
    );
    repo.addArgs(&.{ "--extra-dir", b.fmt("{s}/previous/debs", .{cache}) });
    repo.step.dependOn(&keyring.step);
    repo.step.dependOn(&keyring_next.step);
    return &repo.step;
}

/// MX-01, MX-15: `zig build matrix`, the cells and the report; `matrix-list`, their names.
pub fn full(c: *Ctx) *Step {
    const b = c.b;
    const step = b.step("matrix", "The full QEMU matrix and its report (09-testing MX-15)");
    // MX-01: the cells' names; the arguments after `--` reach run steps only, so a step.
    const list = b.addRunArtifact(c.t.matrix);
    list.addArg("--list");
    b.step("matrix-list", "The cells of the full matrix, one per line").dependOn(&list.step);
    const cache = c.paths.cache orelse {
        const why = "matrix not run: give -Dcache=<dir> (tests/matrix/README.md)";
        step.dependOn(&b.addFail(why).step);
        return step;
    };
    step.dependOn(report(c, cache, b.step("matrix-cells", "The cells of the full matrix")));
    return step;
}

/// MX-15: the nightly cells, chained in `cells_step`, and the report, which fails when a
/// cell failed; also the release's matrix (08-pipeline RL-05).
pub fn report(c: *Ctx, cache: []const u8, cells_step: *Step) *Step {
    const b = c.b;
    const test_repo = testRepo(c, cache);
    const previous_repo = previous(c, cache);
    // MX-16: the screenshot cells after the 30.
    const nightly = cells.nightly;
    var runs: [nightly.len]*Step.Run = undefined;
    for (nightly, 0..) |cell, i| {
        const run = cellRun(c, cell, i, "zig-out/matrix", switch (cell.path) {
            .previous => "zig-out/previous-repo",
            else => "zig-out/test-repo",
        });
        var buf: [cells.max_name]u8 = undefined;
        run.addArgs(&.{ "--result", b.fmt("zig-out/matrix/{s}.result", .{cell.name(&buf)}) });
        run.expectStdOutMatch("matrix: result ");
        if (cell.path == .previous) run.step.dependOn(previous_repo) else {
            run.step.dependOn(testImage(c, cell));
            run.step.dependOn(test_repo.repo);
        }
        runs[i] = run;
        chain(cells_step, runs[0..i], run);
    }
    const run = b.addRunArtifact(c.t.matrix);
    run.setCwd(b.path(""));
    run.addArgs(&.{ "report", "--dir", "zig-out/matrix", "--root", "." });
    run.has_side_effects = true;
    run.step.dependOn(cells_step);
    return &run.step;
}
