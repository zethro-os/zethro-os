// SPDX-License-Identifier: BSD-2-Clause
//! `zig build pkg` (08-pipeline sec. 1 and 3, RP-01): the Debian package `zethro-setup`
//! from the built tool and its unit (03-installer ST-08), by `dpkg-deb` from a tree written
//! under the output directory. The unit is enabled by a link in `multi-user.target.wants`
//! inside the package, so the package has no maintainer script (07-security sec. 5).
//!
//! Invariants: the version passes the Debian version grammar and every path the allow-list
//! of `args.zig` (SC-02); `dpkg-deb` runs by argument vector (ZT-03); writes stay under the
//! output directory (SC-11).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const pkglist = @import("pkglist.zig");

pub const Options = struct {
    /// The built `zethro-setup` binary.
    exe: []const u8,
    /// `conf/systemd/zethro-setup.service`.
    unit: []const u8,
    /// Debian version of the package, the manifest version.
    version: []const u8,
    /// Directory the tree and the package are written to.
    out: []const u8,
};

const Opt = enum { exe, unit, version, out };

pub fn parseArgs(argv: []const []const u8) args.Error!Options {
    const raw = try args.pairs(Opt, argv);
    const version = try args.need(raw.get(.version));
    if (!pkglist.validVersion(version)) return error.BadValue;
    return .{
        .exe = try args.path(try args.need(raw.get(.exe))),
        .unit = try args.path(try args.need(raw.get(.unit))),
        .version = version,
        .out = try args.path(try args.need(raw.get(.out))),
    };
}

/// The `DEBIAN/control` of the package.
pub fn control(w: *Io.Writer, version: []const u8) Io.Writer.Error!void {
    try w.print(
        \\Package: zethro-setup
        \\Version: {s}
        \\Architecture: amd64
        \\Maintainer: Zethro OS <zethro.nest@gmail.com>
        \\Depends: apt, dpkg
        \\Section: admin
        \\Priority: optional
        \\Description: Zethro OS stage 2
        \\ Turns a Debian 13 system into Zethro OS (03-installer sec. 3).
        \\
    , .{version});
}

/// `zethro-setup_<version>_amd64.deb`, allocated in `arena`.
pub fn debName(arena: std.mem.Allocator, version: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "zethro-setup_{s}_amd64.deb", .{version});
}

const unit_dir = "usr/lib/systemd/system";

/// Writes the tree under `<out>/zethro-setup` and the package beside it.
fn build(gpa: std.mem.Allocator, arena: std.mem.Allocator, io: Io, o: Options) ![]const u8 {
    const cwd = Io.Dir.cwd();
    const tree = try std.fmt.allocPrint(arena, "{s}/zethro-setup", .{o.out});
    try cwd.deleteTree(io, tree);
    var root = try cwd.createDirPathOpen(io, tree, .{});
    defer root.close(io);
    for ([_][]const u8{ "DEBIAN", "usr/sbin", unit_dir ++ "/multi-user.target.wants" }) |d|
        try root.createDirPath(io, d);
    // Modes are set, not left to the umask: root-owned and not group-writable in the package.
    for ([_][]const u8{
        ".",       "DEBIAN",          "usr",    "usr/sbin",
        "usr/lib", "usr/lib/systemd", unit_dir, unit_dir ++ "/multi-user.target.wants",
    }) |d| {
        var dir = try root.openDir(io, d, .{ .iterate = true });
        defer dir.close(io);
        try dir.setPermissions(io, .fromMode(0o755));
    }
    var text: Io.Writer.Allocating = .init(arena);
    try control(&text.writer, o.version);
    try root.writeFile(io, .{
        .sub_path = "DEBIAN/control",
        .data = text.written(),
        .flags = .{ .permissions = .fromMode(0o644) },
    });
    const ctl = try root.openFile(io, "DEBIAN/control", .{});
    defer ctl.close(io);
    try ctl.setPermissions(io, .fromMode(0o644));
    try Io.Dir.copyFile(cwd, o.exe, root, "usr/sbin/zethro-setup", io, .{
        .permissions = .fromMode(0o755),
    });
    try Io.Dir.copyFile(cwd, o.unit, root, unit_dir ++ "/zethro-setup.service", io, .{
        .permissions = .fromMode(0o644),
    });
    // ST-08: enabled by the package itself, no maintainer script.
    try root.symLink(
        io,
        "../zethro-setup.service",
        unit_dir ++ "/multi-user.target.wants/zethro-setup.service",
        .{},
    );
    const deb = try std.fmt.allocPrint(arena, "{s}/{s}", .{ o.out, try debName(arena, o.version) });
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

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [1024]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    const o = parseArgs(argv[1..]) catch |err| {
        try w.print("pkg: {t}\nusage: pkg --exe BIN --unit FILE --version V --out DIR\n", .{err});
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

test "parseArgs: all four options, a Debian version, safe paths" {
    const good = [_][]const u8{
        "--exe",     "zig-out/bin/zethro-setup",
        "--unit",    "conf/systemd/zethro-setup.service",
        "--version", "0.1.0",
        "--out",     "zig-out/pkg",
    };
    const o = try parseArgs(&good);
    try testing.expectEqualStrings("0.1.0", o.version);
    try testing.expectEqualStrings("zig-out/pkg", o.out);
    var bad = good;
    bad[5] = "0.1 0";
    try testing.expectError(error.BadValue, parseArgs(&bad));
    bad = good;
    bad[7] = "zig-out/pkg;rm";
    try testing.expectError(error.BadValue, parseArgs(&bad));
    try testing.expectError(error.MissingOption, parseArgs(good[2..]));
}

test "control names the package, its version, amd64, the public identity" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try control(&out.writer, "0.1.0");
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
}

test "debName follows Debian's file naming" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    try testing.expectEqualStrings(
        "zethro-setup_0.1.0_amd64.deb",
        try debName(a.allocator(), "0.1.0"),
    );
}
