// SPDX-License-Identifier: BSD-2-Clause
//! Image builder (08-pipeline sec. 2, 03-installer sec. 1 and 2): from the base image of
//! `conf/base.zon`, verified by SHA-256 before it is read (SC-07, PB-01), it writes one
//! edition's installer image with the preseed, the partition recipe, `late.sh`, the boot
//! menus, the sources file and the pending list, rebuilt by `xorriso` with the base image's
//! own UEFI and BIOS boot layout (PB-02).
//!
//! Tools run by argument vector (ZT-03). The builder reads the repository and the base image
//! and writes only under the cache directory (SC-11); test content (IN-06) is written only for
//! `--variant test`, and the test private key never enters an image.

const std = @import("std");
const pkglist = @import("pkglist.zig");

pub const Variant = enum { product, testing };

pub const Options = struct {
    base: []const u8,
    sha256: [32]u8,
    cache: []const u8,
    edition: pkglist.Edition,
    version: []const u8,
    variant: Variant,
    /// The repository root, where `conf/` is read.
    root: []const u8,
};

pub const ArgError = error{ UnknownOption, MissingValue, MissingOption, Repeated, BadValue };

/// Parses `--name value` pairs: base, sha256, cache, edition (server|desktop), version
/// (`MAJOR.MINOR`), variant (product|test), root.
pub fn parseArgs(args: []const []const u8) ArgError!Options {
    _ = args;
    return error.MissingOption;
}

/// `zethro-os-<version>-<edition>-amd64.iso` (PB-04), with `-test` before the suffix for a
/// test image. Allocated in `arena`.
pub fn outputName(arena: std.mem.Allocator, o: Options) ![]const u8 {
    _ = arena;
    _ = o;
    return "";
}

/// Package names from the output of `xorriso -find /pool -name '*.deb'`: one quoted path per
/// line. Names are copied into `arena`; paths that are not valid pool names are skipped.
pub fn poolNames(arena: std.mem.Allocator, listing: []const u8) !std.StringHashMapUnmanaged(void) {
    _ = arena;
    _ = listing;
    return .empty;
}

/// A file or directory of the stage tree and where it goes in the image.
pub const Map = struct { from: []const u8, to: []const u8 };

/// The `xorriso` argument vector that writes `out` from `base_iso` with `maps` added and the
/// base image's boot records replayed. Allocated in `arena`.
pub fn xorrisoArgv(arena: std.mem.Allocator, base_iso: []const u8, out: []const u8, maps: []const Map) ![]const []const u8 {
    _ = arena;
    _ = base_iso;
    _ = out;
    _ = maps;
    return &.{};
}

pub fn main(init: std.process.Init) !u8 {
    _ = init;
    return 2;
}

const testing = std.testing;

const good_args = [_][]const u8{
    "--base",    "/srv/iso/debian-13.0.0-amd64-DVD-1.iso",
    "--sha256",  "c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92",
    "--cache",   "/srv/cache",
    "--edition", "server",
    "--version", "0.1",
    "--variant", "product",
    "--root",    ".",
};

fn withArg(name: []const u8, value: []const u8) [good_args.len][]const u8 {
    var a = good_args;
    for (0..a.len / 2) |i| {
        if (std.mem.eql(u8, a[2 * i], name)) a[2 * i + 1] = value;
    }
    return a;
}

test "parseArgs accepts a complete build" {
    const o = try parseArgs(&good_args);
    try testing.expectEqual(pkglist.Edition.server, o.edition);
    try testing.expectEqual(Variant.product, o.variant);
    try testing.expectEqualStrings("0.1", o.version);
    try testing.expectEqual(@as(u8, 0xc9), o.sha256[0]);
    try testing.expectEqual(Variant.testing, (try parseArgs(&withArg("--variant", "test"))).variant);
}

test "parseArgs refuses bad values and missing options" {
    const bad = [_][2][]const u8{
        .{ "--edition", "core" },
        .{ "--version", "0.1;x" },
        .{ "--version", "1" },
        .{ "--version", "0.1.0" },
        .{ "--variant", "debug" },
        .{ "--base", "/srv/a,b.iso" },
        .{ "--cache", "-x" },
        .{ "--sha256", "c998" },
    };
    for (bad) |b| try testing.expectError(error.BadValue, parseArgs(&withArg(b[0], b[1])));
    try testing.expectError(error.MissingOption, parseArgs(good_args[2..]));
    try testing.expectError(error.UnknownOption, parseArgs(&(good_args ++ [_][]const u8{ "--net", "x" })));
}

test "outputName follows PB-04, marks test images" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings("zethro-os-0.1-server-amd64.iso", try outputName(arena.allocator(), o));
    const t = try parseArgs(&withArg("--variant", "test"));
    try testing.expectEqualStrings("zethro-os-0.1-server-amd64-test.iso", try outputName(arena.allocator(), t));
}

test "poolNames reads the quoted listing of xorriso" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const names = try poolNames(arena.allocator(),
        \\'/pool/main/c/curl/curl_8.14.1-2_amd64.deb'
        \\'/pool/main/n/nano/nano_8.4-1_amd64.deb'
        \\'/pool/main/x/bad/Bad;x_1_amd64.deb'
        \\
    );
    try testing.expect(names.contains("curl"));
    try testing.expect(names.contains("nano"));
    try testing.expectEqual(@as(u32, 2), names.count());
}

test "xorrisoArgv replays the base boot records and maps the stage tree" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const argv = try xorrisoArgv(arena.allocator(), "/srv/base.iso", "/srv/cache/out.iso", &.{
        .{ .from = "/srv/cache/stage/preseed", .to = "/preseed" },
        .{ .from = "/srv/cache/stage/grub.cfg", .to = "/boot/grub/grub.cfg" },
    });
    const want = [_][]const u8{
        "xorriso",     "-indev",                   "/srv/base.iso",
        "-outdev",     "/srv/cache/out.iso",       "-boot_image",
        "any",         "replay",                   "-map",
        "/srv/cache/stage/preseed", "/preseed",    "-map",
        "/srv/cache/stage/grub.cfg", "/boot/grub/grub.cfg",
    };
    try testing.expectEqual(want.len, argv.len);
    for (want, argv) |a, b| try testing.expectEqualStrings(a, b);
}
