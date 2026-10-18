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
    _ = argv;
    return error.MissingOption;
}

/// The `DEBIAN/control` of the package.
pub fn control(w: *Io.Writer, version: []const u8) Io.Writer.Error!void {
    _ = w;
    _ = version;
}

/// `zethro-setup_<version>_amd64.deb`, allocated in `arena`.
pub fn debName(arena: std.mem.Allocator, version: []const u8) ![]const u8 {
    _ = arena;
    _ = version;
    return error.NotImplemented;
}

pub fn main(init: std.process.Init) !u8 {
    _ = init;
    return 1;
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
