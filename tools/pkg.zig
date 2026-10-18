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
    _ = p;
    return .{ .files = &.{}, .enabled = &.{}, .depends = "", .description = "" };
}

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

pub fn parseArgs(argv: []const []const u8) args.Error!Options {
    _ = argv;
    return error.MissingOption;
}

/// The `DEBIAN/control` of the package.
pub fn control(w: *Io.Writer, p: Package, version: []const u8) Io.Writer.Error!void {
    _ = w;
    _ = p;
    _ = version;
}

/// `<name>_<version>_amd64.deb`, allocated in `arena`.
pub fn debName(arena: std.mem.Allocator, p: Package, version: []const u8) ![]const u8 {
    _ = arena;
    _ = p;
    _ = version;
    return error.NotImplemented;
}

pub fn main(init: std.process.Init) !u8 {
    _ = init;
    return 1;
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
