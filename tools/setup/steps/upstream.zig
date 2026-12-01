// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Step 3 `upstream` of 03-installer sec. 3 (02-base sec. 3, UP-01 to UP-06; ST-13): every
//! archive of `conf/upstream.zon` the edition installs, under `/opt/<name>-<version>` behind
//! the `/opt/<name>` link, with `/usr/local/bin/<program>`; with Lite XL, the Zethro scheme
//! and plugin in its data directory (ED-03), its menu entry and the desktop's default for
//! text files.
//!
//! Invariants: an archive is unpacked only after its SHA-256 matched the pin (SC-03), from
//! the image's pool when it holds it, else downloaded with `curl` over HTTPS from a host of
//! `conf/upstream.zon`; it is unpacked beside its final place and takes its name by rename
//! only once its program exists and its Zethro files are written, so a version is complete
//! when it appears (UP-05); links change by rename (ST-02).

const std = @import("std");
const step = @import("../step.zig");
const upstream = @import("../../upstream.zig");
const sha256 = @import("../../sha256.zig");

pub const step_def: step.Step = .{ .name = "upstream", .check = check, .apply = apply };

/// UP-06, ED-03: the files Lite XL reads from its data directory, by path below it.
pub const lite_xl_data = [_]struct { []const u8, []const u8 }{
    .{ "data/colors/zethro.lua", step.body(@embedFile("conf_lite_xl_colors")) },
    .{ "data/plugins/zethro.lua", step.body(@embedFile("conf_lite_xl_plugin")) },
};

/// ST-13: the menu entry of Lite XL and the desktop's default for text files.
pub const lite_xl_desktop = [_]step.Managed{
    .{
        .path = "usr/local/share/applications/lite-xl.desktop",
        .rule = "ST-13",
        .body = step.body(@embedFile("conf_lite_xl_desktop")),
    },
    .{
        .path = "etc/xdg/zethro/mimeapps.list",
        .rule = "ST-13",
        .body = step.body(@embedFile("conf_mimeapps")),
    },
};

pub fn check(c: *step.Ctx) !bool {
    for (c.upstream.archives) |a| {
        if (!wanted(c, a)) continue;
        if (!try installed(c, a)) return false;
        for (try managed(c, a, try versionedDir(c, a))) |m| if (!try step.current(c, m))
            return false;
    }
    return true;
}

pub fn apply(c: *step.Ctx) !void {
    for (c.upstream.archives) |a| {
        if (!wanted(c, a)) continue;
        if (!try installed(c, a)) try install(c, a);
        for (try managed(c, a, try versionedDir(c, a))) |m| if (!try step.current(c, m))
            try step.install(c, m);
    }
}

fn wanted(c: *step.Ctx, a: upstream.Archive) bool {
    return switch (c.edition) {
        .server => a.wanted(.server),
        .desktop => a.wanted(.desktop),
    };
}

/// The Zethro files of `a`, those of its data directory below `dir` first.
fn managed(c: *step.Ctx, a: upstream.Archive, dir: []const u8) ![]const step.Managed {
    if (!std.mem.eql(u8, a.name, "lite-xl")) return &.{};
    var out: std.ArrayList(step.Managed) = .empty;
    for (lite_xl_data) |d| try out.append(c.arena, .{
        .path = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ dir, d[0] }),
        .rule = "ED-03",
        .body = d[1],
        .comment = .lua,
    });
    try out.appendSlice(c.arena, &lite_xl_desktop);
    return out.items;
}

/// `opt/<name>-<version>`, the versioned directory.
fn versionedDir(c: *step.Ctx, a: upstream.Archive) ![]const u8 {
    return std.fmt.allocPrint(c.arena, "{s}-{s}", .{ a.path[1..], a.version });
}

/// `usr/local/bin/<program>` and its target `/opt/<name>/<program>`.
fn binLink(c: *step.Ctx, a: upstream.Archive) !struct { []const u8, []const u8 } {
    return .{
        try std.fmt.allocPrint(c.arena, "usr/local/bin/{s}", .{a.program}),
        try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ a.path, a.program }),
    };
}

fn installed(c: *step.Ctx, a: upstream.Archive) !bool {
    const dir = try versionedDir(c, a);
    if (!try linksTo(c, a.path[1..], std.fs.path.basename(dir))) return false;
    const link, const target = try binLink(c, a);
    if (!try linksTo(c, link, target)) return false;
    const bin = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ dir, a.program });
    _ = c.root.statFile(c.io, bin, .{}) catch |err|
        return if (err == error.FileNotFound) false else err;
    return true;
}

fn linksTo(c: *step.Ctx, rel: []const u8, target: []const u8) !bool {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const n = c.root.readLink(c.io, rel, &buf) catch |err| switch (err) {
        error.FileNotFound, error.NotLink => return false,
        else => return err,
    };
    return std.mem.eql(u8, buf[0..n], target);
}

/// A link replaced by rename, so it is never missing (ST-02).
fn setLink(c: *step.Ctx, rel: []const u8, target: []const u8) !void {
    if (try linksTo(c, rel, target)) return;
    const dir = std.fs.path.dirname(rel) orelse ".";
    try c.root.createDirPath(c.io, dir);
    const name = std.fs.path.basename(rel);
    const tmp = try std.fmt.allocPrint(c.arena, "{s}/.{s}.zethro-new", .{ dir, name });
    c.root.deleteFile(c.io, tmp) catch |err| if (err != error.FileNotFound) return err;
    try c.root.symLink(c.io, target, tmp, .{});
    try std.Io.Dir.rename(c.root, tmp, c.root, rel, c.io);
}

/// UP-01, UP-04, UP-05: the archive from the pool or by download, checked, unpacked beside
/// its final place without its leading directories, completed with its Zethro files,
/// renamed into place, and the links set.
fn install(c: *step.Ctx, a: upstream.Archive) !void {
    const tarball = try fetchArchive(c, a);
    const dir = try versionedDir(c, a);
    const new = try std.fmt.allocPrint(c.arena, "opt/.{s}.new", .{std.fs.path.basename(dir)});
    try c.root.deleteTree(c.io, new);
    try c.root.createDirPath(c.io, new);
    // tar detects gzip and xz itself on reading.
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(c.arena, &.{ "tar", "-xf", try c.abs(tarball), "-C", try c.abs(new) });
    try argv.append(c.arena, "--no-same-owner");
    if (a.strip > 0) try argv.append(
        c.arena,
        try std.fmt.allocPrint(c.arena, "--strip-components={d}", .{a.strip}),
    );
    _ = try c.must(argv.items);
    const bin = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ new, a.program });
    _ = try c.root.statFile(c.io, bin, .{});
    for (try managed(c, a, new)) |m| {
        if (std.mem.startsWith(u8, m.path, new)) try step.install(c, m);
    }
    try c.root.deleteTree(c.io, dir);
    try std.Io.Dir.rename(c.root, new, c.root, dir, c.io);
    try setLink(c, a.path[1..], std.fs.path.basename(dir));
    const link, const target = try binLink(c, a);
    try setLink(c, link, target);
}

/// The archive's path below the root after its SHA-256 matched: the pool's copy, else a
/// download over HTTPS from the pinned URL (SC-03).
fn fetchArchive(c: *step.Ctx, a: upstream.Archive) ![]const u8 {
    var want: [32]u8 = undefined;
    _ = try std.fmt.hexToBytes(&want, a.sha256);
    const pooled = try std.fmt.allocPrint(c.arena, "var/lib/zethro/pool/{s}", .{a.file});
    if (sha256.matches(c.arena, c.io, c.root, pooled, want)) |same| {
        if (same) return pooled;
    } else |err| if (err != error.FileNotFound) return err;
    try c.root.createDirPath(c.io, "var/lib/zethro/upstream");
    const kept = try std.fmt.allocPrint(c.arena, "var/lib/zethro/upstream/{s}", .{a.file});
    const part = try std.fmt.allocPrint(c.arena, "{s}.part", .{kept});
    const link = try upstream.url(c.arena, a);
    const to = try c.abs(part);
    const got = try c.run(&.{
        "curl", "--proto", "=https", "--tlsv1.2", "-sS", "-f", "-L", "-o", to, link,
    });
    if (!got.ok) return error.UpstreamUnavailable;
    if (!try sha256.matches(c.arena, c.io, c.root, part, want)) {
        try c.root.deleteFile(c.io, part);
        return error.UpstreamChecksum;
    }
    try std.Io.Dir.rename(c.root, part, c.root, kept, c.io);
    return kept;
}

const testing = std.testing;
const fake = @import("../fake.zig");

/// The SHA-256 of the three bytes "abc", every test archive's content.
const abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

/// A pin of version 1.0.0 named `name`, installed under `/opt/<name>`.
fn pin(
    comptime name: []const u8,
    comptime file: []const u8,
    edition: upstream.Edition,
    strip: u2,
) upstream.Archive {
    return .{
        .name = name,
        .version = "1.0.0",
        .url_dir = "https://github.com/example/releases/download/v1.0.0",
        .asset = file,
        .sha256 = abc,
        .file = file,
        .path = "/opt/" ++ name,
        .edition = edition,
        .strip = strip,
        .program = name,
    };
}

const test_pins: upstream.Upstream = .{ .hosts = &.{"github.com"}, .archives = &.{
    pin("zig", "zig-1.0.0.tar.xz", .both, 1),
    pin("lite-xl", "lite-xl-1.0.0.tar.gz", .desktop, 1),
    pin("starship", "starship-1.0.0.tar.gz", .both, 0),
} };

/// A stage-1 system of `edition` with every archive in the pool; unpacking an archive
/// creates its program.
fn stage1(t: *fake.Root, edition: step.Edition) !void {
    t.ctx.upstream = test_pins;
    t.ctx.edition = edition;
    const done: step.Output = .{ .ok = true, .stdout = "", .stderr = "" };
    for (test_pins.archives) |a| {
        const pooled = try std.fmt.allocPrint(t.ctx.arena, "var/lib/zethro/pool/{s}", .{a.file});
        try t.write(pooled, "abc");
        const prefix = try std.fmt.allocPrint(
            t.ctx.arena,
            "tar -xf {s}/var/lib/zethro/pool/{s}",
            .{ t.ctx.root_path, a.file },
        );
        const bin = try std.fmt.allocPrint(
            t.ctx.arena,
            "opt/.{s}-1.0.0.new/{s}",
            .{ a.name, a.name },
        );
        try t.fake.onCreating(prefix, done, .{ .path = bin, .data = "binary" });
    }
}

fn expectLink(t: *fake.Root, rel: []const u8, want: []const u8) !void {
    var buf: [256]u8 = undefined;
    const n = try t.ctx.root.readLink(t.ctx.io, rel, &buf);
    try testing.expectEqualStrings(want, buf[0..n]);
}

test "server: Zig and Starship from the pool, links set, no Lite XL; then check" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t, .server);
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(!t.fake.called("curl"));
    try expectLink(t, "opt/zig", "zig-1.0.0");
    try expectLink(t, "usr/local/bin/zig", "/opt/zig/zig");
    try expectLink(t, "opt/starship", "starship-1.0.0");
    try expectLink(t, "usr/local/bin/starship", "/opt/starship/starship");
    try testing.expect(try t.ctx.read("opt/lite-xl-1.0.0/lite-xl") == null);
    try testing.expect(try t.ctx.read(lite_xl_desktop[0].path) == null);
    try testing.expect(try check(&t.ctx));
}

test "the leading directory is stripped for Zig, not for Starship (UP-05)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t, .server);
    try apply(&t.ctx);
    var zig = false;
    var star = false;
    for (t.fake.calls.items) |call| {
        if (!std.mem.startsWith(u8, call, "tar ")) continue;
        const strips = std.mem.endsWith(u8, call, " --strip-components=1");
        if (std.mem.indexOf(u8, call, "/zig-1.0.0.tar.xz ") != null) zig = strips;
        if (std.mem.indexOf(u8, call, "/starship-1.0.0.tar.gz ") != null) star = !strips;
    }
    try testing.expect(zig and star);
}

test "desktop: Lite XL with its scheme and plugin inside the version, menu entry, default" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t, .desktop);
    try apply(&t.ctx);
    try expectLink(t, "opt/lite-xl", "lite-xl-1.0.0");
    try expectLink(t, "usr/local/bin/lite-xl", "/opt/lite-xl/lite-xl");
    const colors = (try t.ctx.read("opt/lite-xl-1.0.0/data/colors/zethro.lua")).?;
    try testing.expect(std.mem.startsWith(u8, colors, "-- Managed by zethro-setup; rule ED-03"));
    try testing.expect(std.mem.indexOf(u8, colors, "#15121F") != null);
    const plugin = (try t.ctx.read("opt/lite-xl-1.0.0/data/plugins/zethro.lua")).?;
    try testing.expect(std.mem.indexOf(u8, plugin, "mod-version:3") != null);
    try testing.expect(std.mem.indexOf(u8, plugin, "colors.zethro") != null);
    const entry = (try t.ctx.read(lite_xl_desktop[0].path)).?;
    try testing.expect(std.mem.indexOf(u8, entry, "\nExec=/usr/local/bin/lite-xl %F\n") != null);
    const mime = (try t.ctx.read(lite_xl_desktop[1].path)).?;
    try testing.expect(std.mem.indexOf(u8, mime, "\ntext/plain=lite-xl.desktop\n") != null);
    try testing.expect(try check(&t.ctx));
}

test "a changed scheme is rewritten in place; the archive is not unpacked again" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t, .desktop);
    try apply(&t.ctx);
    try t.write("opt/lite-xl-1.0.0/data/colors/zethro.lua", "-- old\n");
    const calls = t.fake.calls.items.len;
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expectEqual(calls, t.fake.calls.items.len);
    try testing.expect(try check(&t.ctx));
}

test "without the pool, an archive is downloaded over HTTPS and checked before unpacking" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t, .server);
    try t.ctx.root.deleteFile(t.ctx.io, "var/lib/zethro/pool/starship-1.0.0.tar.gz");
    try t.fake.onCreating("curl ", .{ .ok = true, .stdout = "", .stderr = "" }, .{
        .path = "var/lib/zethro/upstream/starship-1.0.0.tar.gz.part",
        .data = "abc",
    });
    const kept = "tar -xf {s}/var/lib/zethro/upstream/";
    try t.fake.onCreating(
        try std.fmt.allocPrint(t.ctx.arena, kept, .{t.ctx.root_path}),
        .{ .ok = true, .stdout = "", .stderr = "" },
        .{ .path = "opt/.starship-1.0.0.new/starship", .data = "binary" },
    );
    try apply(&t.ctx);
    try testing.expect(t.fake.called("curl --proto =https --tlsv1.2 -sS -f -L -o "));
    try expectLink(t, "opt/starship", "starship-1.0.0");
}

test "an archive that does not match its pin is never unpacked (N)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t, .server);
    try t.write("var/lib/zethro/pool/zig-1.0.0.tar.xz", "abd");
    try t.fake.onCreating("curl ", .{ .ok = true, .stdout = "", .stderr = "" }, .{
        .path = "var/lib/zethro/upstream/zig-1.0.0.tar.xz.part",
        .data = "abd",
    });
    try testing.expectError(error.UpstreamChecksum, apply(&t.ctx));
    try testing.expect(!t.fake.called("tar "));
    try testing.expect(try t.ctx.read("opt/zig") == null);
    try testing.expect(try t.ctx.read("var/lib/zethro/upstream/zig-1.0.0.tar.xz.part") == null);
}

test "offline without the pool, the step stops; the next boot tries again (ST-05)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t, .server);
    try t.ctx.root.deleteFile(t.ctx.io, "var/lib/zethro/pool/zig-1.0.0.tar.xz");
    try t.fake.refuse("curl ", "Could not resolve host");
    try testing.expectError(error.UpstreamUnavailable, apply(&t.ctx));
    try testing.expect(!t.fake.called("tar "));
}

test "an archive without its program is not renamed into place" {
    var t = try fake.Root.init();
    defer t.deinit();
    try stage1(t, .server);
    // A tar run that creates nothing: the later rule wins over stage1's.
    const zig = "tar -xf {s}/var/lib/zethro/pool/zig";
    try t.fake.on(
        try std.fmt.allocPrint(t.ctx.arena, zig, .{t.ctx.root_path}),
        .{ .ok = true, .stdout = "", .stderr = "" },
    );
    try testing.expectError(error.FileNotFound, apply(&t.ctx));
    try testing.expect(try t.ctx.read("opt/zig") == null);
}

test "the Lite XL files: the scheme takes only colours of the design sheet and terminal scheme" {
    const design = @embedFile("theme_design");
    const terminal = @embedFile("theme_terminal");
    var it = std.mem.splitScalar(u8, lite_xl_data[0][1], '"');
    while (it.next()) |part| {
        if (part.len != 7 or part[0] != '#') continue;
        const known = std.mem.indexOf(u8, design, part) != null or
            std.mem.indexOf(u8, terminal, part) != null;
        if (!known) std.debug.print("colour {s} is in neither sheet\n", .{part});
        try testing.expect(known);
    }
}
