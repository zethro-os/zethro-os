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
const args = @import("args.zig");
const base = @import("base.zig");
const epoch_mod = @import("epoch.zig");
const imagefiles = @import("imagefiles.zig");
const build = @import("image_build.zig");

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
    /// The `zethro-setup` package for the pool (03-installer IN-02).
    setup: []const u8,
    /// The `zethro-doctor` package for the pool (09-testing sec. 5).
    doctor: []const u8,
    /// The `zethro-theme` package for the pool of the desktop (04-desktop TH-01).
    theme: ?[]const u8,
    /// The `zethro-examples` package for the pool (05-shell-tools DV-01).
    examples: []const u8,
    /// The `zethro-keyring` package for the pool (08-pipeline RP-02).
    keyring: []const u8,
    /// The `zethro-update` package for the pool (08-pipeline sec. 4).
    update: []const u8,
    /// The installer skin of `zig build theme` (04-desktop BT-01, 03-installer IN-12).
    skin: []const u8,
    /// The installer's tool `zethro-di` (03-installer IN-11).
    di: []const u8,
    /// 08-pipeline PB-01: the commit date, or `SOURCE_DATE_EPOCH` without git.
    epoch: ?[]const u8 = null,
    /// The environment, which `xorriso` gets with the date set.
    environ: ?*const std.process.Environ.Map = null,
};

pub const ArgError = args.Error;

const Opt = enum {
    base,
    sha256,
    cache,
    edition,
    version,
    variant,
    root,
    setup,
    doctor,
    examples,
    keyring,
    update,
    theme,
    skin,
    di,
};

const usage =
    \\usage: image --base ISO --sha256 HEX --cache DIR --edition server|desktop
    \\             --version MAJOR.MINOR --variant product|test --root DIR --setup DEB
    \\             --doctor DEB --examples DEB --keyring DEB --update DEB --skin DIR --di FILE
    \\             [--theme DEB (desktop)]
    \\
;

/// Parses `--name value` pairs: base, sha256, cache, edition (server|desktop), version
/// (`MAJOR.MINOR`), variant (product|test), root, setup, doctor, examples, keyring, skin, di; theme
/// on the desktop only.
pub fn parseArgs(argv: []const []const u8) ArgError!Options {
    const raw = try args.pairs(Opt, argv);
    const variant = try args.need(raw.get(.variant));
    const edition = try args.oneOf(pkglist.Edition, try args.need(raw.get(.edition)));
    if ((edition == .desktop) != (raw.get(.theme) != null)) return error.MissingOption;
    return .{
        .base = try args.path(try args.need(raw.get(.base))),
        .sha256 = try args.sha256(try args.need(raw.get(.sha256))),
        .cache = try args.path(try args.need(raw.get(.cache))),
        .edition = edition,
        .version = try checkVersion(try args.need(raw.get(.version))),
        .variant = if (std.mem.eql(u8, variant, "product"))
            .product
        else if (std.mem.eql(u8, variant, "test"))
            .testing
        else
            return error.BadValue,
        .root = try args.path(try args.need(raw.get(.root))),
        .setup = try args.path(try args.need(raw.get(.setup))),
        .doctor = try args.path(try args.need(raw.get(.doctor))),
        .theme = if (raw.get(.theme)) |t| try args.path(t) else null,
        .examples = try args.path(try args.need(raw.get(.examples))),
        .keyring = try args.path(try args.need(raw.get(.keyring))),
        .update = try args.path(try args.need(raw.get(.update))),
        .skin = try args.path(try args.need(raw.get(.skin))),
        .di = try args.path(try args.need(raw.get(.di))),
    };
}

/// `MAJOR.MINOR` (01-overview sec. 5).
fn checkVersion(s: []const u8) ArgError![]const u8 {
    const dot = std.mem.indexOfScalar(u8, s, '.') orelse return error.BadValue;
    for ([_][]const u8{ s[0..dot], s[dot + 1 ..] }) |part| {
        if (part.len == 0 or part.len > 3) return error.BadValue;
        for (part) |c| if (!std.ascii.isDigit(c)) return error.BadValue;
    }
    return s;
}

/// `zethro-os-<version>-<edition>-amd64.iso` (PB-04), with `-test` before the suffix for a
/// test image. Allocated in `arena`.
pub fn outputName(arena: std.mem.Allocator, o: Options) ![]const u8 {
    const suffix = if (o.variant == .testing) "-test" else "";
    return std.fmt.allocPrint(
        arena,
        "zethro-os-{s}-{t}-amd64{s}.iso",
        .{ o.version, o.edition, suffix },
    );
}

/// Package names from the output of `xorriso -find /pool -name '*.deb'`: one quoted path per
/// line. Names are copied into `arena`; paths that are not valid pool names are skipped.
pub fn poolNames(arena: std.mem.Allocator, listing: []const u8) !std.StringHashMapUnmanaged(void) {
    var names: std.StringHashMapUnmanaged(void) = .empty;
    var it = std.mem.splitScalar(u8, listing, '\n');
    while (it.next()) |line| {
        const path = std.mem.trim(u8, line, "' \r");
        const name = imagefiles.poolName(path) orelse continue;
        try names.put(arena, try arena.dupe(u8, name), {});
    }
    return names;
}

/// A file or directory of the stage tree and where it goes in the image.
pub const Map = struct { from: []const u8, to: []const u8 };

/// The `xorriso` argument vector that writes `out` from `base_iso` with `maps` added and the
/// base image's boot records replayed. Allocated in `arena`.
pub fn xorrisoArgv(
    arena: std.mem.Allocator,
    base_iso: []const u8,
    out: []const u8,
    maps: []const Map,
    epoch: ?[]const u8,
) ![]const []const u8 {
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(arena, &.{
        "xorriso", "-indev", base_iso, "-outdev", out, "-boot_image", "any", "replay",
    });
    for (maps) |m| try argv.appendSlice(arena, &.{ "-map", m.from, m.to });
    // PB-01: what the build wrote, dated by the commit; xorriso takes the rest of its dates
    // from SOURCE_DATE_EPOCH itself.
    if (epoch) |e| {
        const date = try std.fmt.allocPrint(arena, "={s}", .{e});
        try argv.appendSlice(arena, &.{ "-alter_date_r", "b", date });
        for (maps) |m| try argv.append(arena, m.to);
        try argv.append(arena, "--");
    }
    return argv.items;
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    // 08-pipeline PB-05: `image fetch-base --cache DIR --root DIR`, the base image once.
    if (argv.len == 6 and std.mem.eql(u8, argv[1], "fetch-base")) {
        @import("fetch_base_run.zig").command(init, w, argv[2..]) catch |err| {
            try w.print("image: base: failed: {t}\n", .{err});
            try w.flush();
            return 1;
        };
        try w.flush();
        return 0;
    }
    var o = parseArgs(argv[1..]) catch |err| {
        try w.print("image: {t}\n{s}", .{ err, usage });
        try w.flush();
        return 2;
    };
    // PB-01: no image without the commit date or SOURCE_DATE_EPOCH.
    o.environ = init.environ_map;
    o.epoch = try epoch_mod.resolve(init.gpa, arena, init.io, o.root, init.environ_map) orelse {
        try w.writeAll("image: failed: no commit date: git finds no repository and " ++
            "SOURCE_DATE_EPOCH is not set (08-pipeline PB-01)\n");
        try w.flush();
        return 1;
    };
    build.run(init.gpa, arena, init.io, w, o) catch |err| {
        try w.print("image: failed: {t}\n", .{err});
        try w.flush();
        return 1;
    };
    try w.flush();
    return 0;
}

// The build sequence is reached only through `main`, which a test build does not analyse;
// its recipe module is named here so that its tests run (IN-01).
test {
    _ = args;
    _ = imagefiles;
    _ = build;
    _ = @import("partman.zig");
    _ = @import("image_pool.zig");
    _ = @import("testimage.zig");
    _ = @import("image_repo.zig");
    _ = epoch_mod;
    _ = @import("fetch_base.zig");
}

const testing = std.testing;

const good_args = [_][]const u8{
    "--base",     "/srv/iso/debian-13.0.0-amd64-DVD-1.iso",
    "--sha256",   "c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92",
    "--cache",    "/srv/cache",
    "--edition",  "server",
    "--version",  "0.1",
    "--variant",  "product",
    "--root",     ".",
    "--setup",    "zig-out/pkg/zethro-setup_0.1.0_amd64.deb",
    "--doctor",   "zig-out/pkg/zethro-doctor_0.1.0_amd64.deb",
    "--examples", "zig-out/pkg/zethro-examples_0.1.0_all.deb",
    "--keyring",  "zig-out/pkg/zethro-keyring_0.1.0_all.deb",
    "--update",   "zig-out/pkg/zethro-update_0.1.0_amd64.deb",
    "--skin",     "zig-out/installer-skin",
    "--di",       "zig-out/bin/zethro-di",
};

fn withArg(name: []const u8, value: []const u8) [good_args.len][]const u8 {
    var a = good_args;
    for (0..a.len / 2) |i| {
        if (std.mem.eql(u8, a[2 * i], name)) a[2 * i + 1] = value;
    }
    return a;
}

test "parseArgs: the theme package with the desktop, never with the server" {
    try testing.expectError(error.MissingOption, parseArgs(&(good_args ++ [_][]const u8{
        "--theme", "zig-out/pkg/zethro-theme_0.1.0_all.deb",
    })));
    const desktop = withArg("--edition", "desktop");
    try testing.expectError(error.MissingOption, parseArgs(&desktop));
    const o = try parseArgs(&(desktop ++ [_][]const u8{
        "--theme", "zig-out/pkg/zethro-theme_0.1.0_all.deb",
    }));
    try testing.expectEqualStrings("zig-out/pkg/zethro-theme_0.1.0_all.deb", o.theme.?);
}

test "parseArgs: the examples package on both editions (05-shell-tools DV-01)" {
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings("zig-out/pkg/zethro-examples_0.1.0_all.deb", o.examples);
    try testing.expectError(error.MissingOption, parseArgs(good_args[0 .. good_args.len - 6]));
}

test "parseArgs: the keyring package on every image (08-pipeline RP-02)" {
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings("zig-out/pkg/zethro-keyring_0.1.0_all.deb", o.keyring);
    var without: [good_args.len - 2][]const u8 = undefined;
    var n: usize = 0;
    for (0..good_args.len / 2) |i| {
        if (std.mem.eql(u8, good_args[2 * i], "--keyring")) continue;
        without[n] = good_args[2 * i];
        without[n + 1] = good_args[2 * i + 1];
        n += 2;
    }
    try testing.expectError(error.MissingOption, parseArgs(&without));
    try testing.expectError(error.BadValue, parseArgs(&withArg("--keyring", "a,b")));
}

test "parseArgs: the updater on every image (08-pipeline sec. 4)" {
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings("zig-out/pkg/zethro-update_0.1.0_amd64.deb", o.update);
    try testing.expectError(error.BadValue, parseArgs(&withArg("--update", "a b")));
}

test "parseArgs: the installer skin and zethro-di (03-installer IN-11, IN-12)" {
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings("zig-out/installer-skin", o.skin);
    try testing.expectEqualStrings("zig-out/bin/zethro-di", o.di);
    try testing.expectError(error.MissingOption, parseArgs(good_args[0 .. good_args.len - 2]));
    try testing.expectError(error.BadValue, parseArgs(&withArg("--skin", "a b")));
}

test "parseArgs accepts a complete build" {
    const o = try parseArgs(&good_args);
    try testing.expectEqual(pkglist.Edition.server, o.edition);
    try testing.expectEqual(Variant.product, o.variant);
    try testing.expectEqualStrings("0.1", o.version);
    try testing.expectEqual(@as(u8, 0xc9), o.sha256[0]);
    try testing.expectEqual(
        Variant.testing,
        (try parseArgs(&withArg("--variant", "test"))).variant,
    );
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
    try testing.expectError(
        error.UnknownOption,
        parseArgs(&(good_args ++ [_][]const u8{ "--net", "x" })),
    );
}

test "outputName follows PB-04, marks test images" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const o = try parseArgs(&good_args);
    try testing.expectEqualStrings(
        "zethro-os-0.1-server-amd64.iso",
        try outputName(arena.allocator(), o),
    );
    // 09-testing MX-13: a test image by its variant, which only a test image takes.
    const test_args = withArg("--variant", "test") ++ [_][]const u8{
        "--encrypt", "yes", "--network", "dhcp",
    };
    const t = try parseArgs(&test_args);
    try testing.expectEqualStrings(
        "zethro-os-0.1-server-amd64-test-encrypted-dhcp.iso",
        try outputName(arena.allocator(), t),
    );
    try testing.expect(t.encrypt.? and !t.static.?);
    const plain = withArg("--variant", "test") ++ [_][]const u8{
        "--encrypt", "no", "--network", "static",
    };
    const p = try parseArgs(&plain);
    try testing.expectEqualStrings(
        "zethro-os-0.1-server-amd64-test-plain-static.iso",
        try outputName(arena.allocator(), p),
    );
    try testing.expectEqualStrings("plain-static", (try variantOf(arena.allocator(), p)).?);
    try testing.expectError(error.MissingOption, parseArgs(&withArg("--variant", "test")));
    const product_variant = good_args ++ [_][]const u8{ "--encrypt", "yes", "--network", "dhcp" };
    try testing.expectError(error.BadValue, parseArgs(&product_variant));
    const maybe = [_][]const u8{ "--encrypt", "maybe", "--network", "dhcp" };
    const bad = withArg("--variant", "test") ++ maybe;
    try testing.expectError(error.BadValue, parseArgs(&bad));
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
    }, null);
    const want = [_][]const u8{
        "xorriso",                   "-indev",              "/srv/base.iso",
        "-outdev",                   "/srv/cache/out.iso",  "-boot_image",
        "any",                       "replay",              "-map",
        "/srv/cache/stage/preseed",  "/preseed",            "-map",
        "/srv/cache/stage/grub.cfg", "/boot/grub/grub.cfg",
    };
    try testing.expectEqual(want.len, argv.len);
    for (want, argv) |a, b| try testing.expectEqualStrings(a, b);
}

test "xorrisoArgv with the commit date: every mapped path dated by it (08-pipeline PB-01)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const maps = [_]Map{
        .{ .from = "/srv/cache/stage/preseed", .to = "/preseed" },
        .{ .from = "/srv/cache/stage/zethro", .to = "/zethro" },
    };
    const argv = try xorrisoArgv(arena.allocator(), "/b.iso", "/o.iso", &maps, "1792800000");
    const tail = [_][]const u8{ "-alter_date_r", "b", "=1792800000", "/preseed", "/zethro", "--" };
    try testing.expectEqual(8 + 6 + tail.len, argv.len);
    for (tail, argv[argv.len - tail.len ..]) |a, b| try testing.expectEqualStrings(a, b);
}
