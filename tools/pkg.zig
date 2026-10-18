// SPDX-License-Identifier: BSD-2-Clause
//! `zig build pkg` (08-pipeline sec. 1 and 3, RP-01): the Debian packages of the Zethro tools,
//! `zethro-setup` with its unit (03-installer ST-08) and `zethro-doctor` with its ruleset
//! listing (09-testing sec. 5), each by `dpkg-deb` from a tree written under the output
//! directory. The setup unit is enabled by a link in `multi-user.target.wants` inside the
//! package, so no package has a maintainer script (07-security sec. 5).
//!
//! Invariants: the package name is one of the table's, the version passes the Debian version
//! grammar and every path the allow-list of `args.zig` (SC-02); `dpkg-deb` runs by argument
//! vector (ZT-03); writes stay under the output directory (SC-11); modes are set, not left
//! to the umask.

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const pkglist = @import("pkglist.zig");

pub const Package = enum { @"zethro-setup", @"zethro-doctor" };

/// A file of the repository and where the package installs it, with its mode.
pub const File = struct { from: []const u8, to: []const u8, mode: std.posix.mode_t };

/// What a package holds besides its binary in `usr/sbin`, its dependencies and description.
pub const Spec = struct {
    files: []const File,
    /// Units enabled by a link the package ships (ST-08).
    enabled: []const []const u8,
    depends: []const u8,
    description: []const u8,
};

pub fn spec(p: Package) Spec {
    return switch (p) {
        .@"zethro-setup" => .{
            .files = &.{.{
                .from = "conf/systemd/zethro-setup.service",
                .to = unit_dir ++ "/zethro-setup.service",
                .mode = 0o644,
            }},
            .enabled = &.{"zethro-setup.service"},
            .depends = "apt, dpkg",
            .description = "Zethro OS stage 2\n Turns a Debian 13 system into Zethro OS " ++
                "(03-installer sec. 3).",
        },
        .@"zethro-doctor" => .{
            .files = &.{.{
                .from = "conf/doctor/nft-list.conf",
                .to = "usr/share/zethro/doctor/nft-list.conf",
                .mode = 0o644,
            }},
            .enabled = &.{},
            .depends = "nftables, iproute2, util-linux",
            .description = "Zethro OS checker\n Verifies a running Zethro OS system, one line " ++
                "per requirement (09-testing sec. 5).",
        },
    };
}

const unit_dir = "usr/lib/systemd/system";

pub const Options = struct {
    name: Package,
    /// The built binary.
    exe: []const u8,
    /// The repository root, where the files of the spec are read.
    root: []const u8,
    /// Debian version of the package, the manifest version.
    version: []const u8,
    /// Directory the tree and the package are written to.
    out: []const u8,
};

const Opt = enum { name, exe, root, version, out };

pub fn parseArgs(argv: []const []const u8) args.Error!Options {
    const raw = try args.pairs(Opt, argv);
    const version = try args.need(raw.get(.version));
    if (!pkglist.validVersion(version)) return error.BadValue;
    return .{
        .name = try args.oneOf(Package, try args.need(raw.get(.name))),
        .exe = try args.path(try args.need(raw.get(.exe))),
        .root = try args.path(try args.need(raw.get(.root))),
        .version = version,
        .out = try args.path(try args.need(raw.get(.out))),
    };
}

/// The `DEBIAN/control` of the package.
pub fn control(w: *Io.Writer, p: Package, version: []const u8) Io.Writer.Error!void {
    const s = spec(p);
    try w.print(
        \\Package: {t}
        \\Version: {s}
        \\Architecture: amd64
        \\Maintainer: Zethro OS <zethro.nest@gmail.com>
        \\Depends: {s}
        \\Section: admin
        \\Priority: optional
        \\Description: {s}
        \\
    , .{ p, version, s.depends, s.description });
}

/// `<name>_<version>_amd64.deb`, allocated in `arena`.
pub fn debName(arena: std.mem.Allocator, p: Package, version: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "{t}_{s}_amd64.deb", .{ p, version });
}

/// Writes the tree under `<out>/<name>` and the package beside it; returns its path.
fn build(gpa: std.mem.Allocator, arena: std.mem.Allocator, io: Io, o: Options) ![]const u8 {
    const cwd = Io.Dir.cwd();
    const s = spec(o.name);
    const tree = try std.fmt.allocPrint(arena, "{s}/{t}", .{ o.out, o.name });
    try cwd.deleteTree(io, tree);
    var root = try cwd.createDirPathOpen(io, tree, .{ .open_options = .{ .iterate = true } });
    defer root.close(io);
    var src = try cwd.openDir(io, o.root, .{});
    defer src.close(io);
    try root.createDirPath(io, "DEBIAN");
    try place(io, root, "DEBIAN/control", try controlText(arena, o), 0o644);
    try copy(io, cwd, o.exe, root, try std.fmt.allocPrint(arena, "usr/sbin/{t}", .{o.name}), 0o755);
    for (s.files) |f| try copy(io, src, f.from, root, f.to, f.mode);
    for (s.enabled) |unit| {
        // ST-08: enabled by the package itself, no maintainer script.
        try root.createDirPath(io, unit_dir ++ "/multi-user.target.wants");
        const wants = unit_dir ++ "/multi-user.target.wants/{s}";
        const link = try std.fmt.allocPrint(arena, wants, .{unit});
        try root.symLink(io, try std.fmt.allocPrint(arena, "../{s}", .{unit}), link, .{});
    }
    try fixDirModes(arena, io, root);
    const name = try debName(arena, o.name, o.version);
    const deb = try std.fmt.allocPrint(arena, "{s}/{s}", .{ o.out, name });
    const part = try std.fmt.allocPrint(arena, "{s}.part", .{deb});
    const res = try std.process.run(gpa, io, .{
        .argv = &.{ "dpkg-deb", "--root-owner-group", "-Zxz", "--build", tree, part },
        .stdout_limit = .limited(1 << 16),
        .stderr_limit = .limited(1 << 16),
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    if (!res.term.success()) return error.DpkgDebFailed;
    try Io.Dir.rename(cwd, part, cwd, deb, io);
    return deb;
}

fn controlText(arena: std.mem.Allocator, o: Options) ![]const u8 {
    var text: Io.Writer.Allocating = .init(arena);
    try control(&text.writer, o.name, o.version);
    return text.written();
}

/// Writes `data` at `path` below `root` with `mode`, set explicitly, not by the umask.
fn place(io: Io, root: Io.Dir, path: []const u8, data: []const u8, mode: std.posix.mode_t) !void {
    try root.writeFile(io, .{ .sub_path = path, .data = data });
    const f = try root.openFile(io, path, .{});
    defer f.close(io);
    try f.setPermissions(io, .fromMode(mode));
}

fn copy(
    io: Io,
    from_dir: Io.Dir,
    from: []const u8,
    root: Io.Dir,
    to: []const u8,
    mode: std.posix.mode_t,
) !void {
    if (std.fs.path.dirname(to)) |d| try root.createDirPath(io, d);
    try Io.Dir.copyFile(from_dir, from, root, to, io, .{ .permissions = .fromMode(mode) });
}

/// Every directory of the tree to 0755: root-owned and not group-writable in the package.
fn fixDirModes(arena: std.mem.Allocator, io: Io, root: Io.Dir) !void {
    try root.setPermissions(io, .fromMode(0o755));
    var walker = try root.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |e| {
        if (e.kind != .directory) continue;
        var dir = try root.openDir(io, e.path, .{ .iterate = true });
        defer dir.close(io);
        try dir.setPermissions(io, .fromMode(0o755));
    }
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [1024]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    const o = parseArgs(argv[1..]) catch |err| {
        try w.print("pkg: {t}\nusage: pkg --name PACKAGE --exe BIN --root DIR --version V " ++
            "--out DIR\n", .{err});
        try w.flush();
        return 2;
    };
    const deb = build(init.gpa, arena, init.io, o) catch |err| {
        try w.print("pkg: failed: {t}\n", .{err});
        try w.flush();
        return 1;
    };
    try w.print("pkg: {s}\n", .{deb});
    try w.flush();
    return 0;
}

const testing = std.testing;

const good = [_][]const u8{
    "--name",    "zethro-doctor",
    "--exe",     "zig-out/bin/zethro-doctor",
    "--root",    ".",
    "--version", "0.1.0",
    "--out",     "zig-out/pkg",
};

test "parseArgs: a known package, a Debian version, safe paths" {
    const o = try parseArgs(&good);
    try testing.expectEqual(Package.@"zethro-doctor", o.name);
    try testing.expectEqualStrings("0.1.0", o.version);
    try testing.expectEqualStrings("zig-out/pkg", o.out);
    var bad = good;
    bad[1] = "zethro-other";
    try testing.expectError(error.BadValue, parseArgs(&bad));
    bad = good;
    bad[7] = "0.1 0";
    try testing.expectError(error.BadValue, parseArgs(&bad));
    bad = good;
    bad[9] = "zig-out/pkg;rm";
    try testing.expectError(error.BadValue, parseArgs(&bad));
    try testing.expectError(error.MissingOption, parseArgs(good[2..]));
}

test "control names the package, its version, amd64, the public identity" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try control(&out.writer, .@"zethro-setup", "0.1.0");
    const c = out.written();
    for ([_][]const u8{
        "Package: zethro-setup\n",
        "Version: 0.1.0\n",
        "Architecture: amd64\n",
        "Maintainer: Zethro OS <zethro.nest@gmail.com>\n",
        "Depends: apt, dpkg\n",
        "Description: ",
    }) |want| try testing.expect(std.mem.indexOf(u8, c, want) != null);
    try testing.expect(std.mem.endsWith(u8, c, "\n"));
    var doc: Io.Writer.Allocating = .init(testing.allocator);
    defer doc.deinit();
    try control(&doc.writer, .@"zethro-doctor", "0.1.0");
    try testing.expect(std.mem.indexOf(u8, doc.written(), "Package: zethro-doctor\n") != null);
}

test "specs: the setup unit enabled by a link; the doctor's ruleset listing" {
    const s = spec(.@"zethro-setup");
    try testing.expectEqualStrings("conf/systemd/zethro-setup.service", s.files[0].from);
    try testing.expectEqualStrings("zethro-setup.service", s.enabled[0]);
    const d = spec(.@"zethro-doctor");
    try testing.expectEqualStrings("usr/share/zethro/doctor/nft-list.conf", d.files[0].to);
    try testing.expectEqual(@as(usize, 0), d.enabled.len);
}

test "debName follows Debian's file naming" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    try testing.expectEqualStrings(
        "zethro-doctor_0.1.0_amd64.deb",
        try debName(a.allocator(), .@"zethro-doctor", "0.1.0"),
    );
}
