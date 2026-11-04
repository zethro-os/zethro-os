// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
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
    /// The `zethro-doc` package for the pool (05-shell-tools DV-06).
    docs: []const u8,
    /// The `zethro-verify` package for the pool (08-pipeline RP-10).
    verify: []const u8,
    /// The installer skin of `zig build theme` (04-desktop BT-01, 03-installer IN-12).
    skin: []const u8,
    /// The installer's tool `zethro-di` (03-installer IN-11).
    di: []const u8,
    /// 09-testing MX-13: a test image's variant, encryption and a static address.
    encrypt: ?bool = null,
    static: ?bool = null,
    /// 09-testing MX-17: the server's test image with the security options answered.
    options: bool = false,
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
    docs,
    verify,
    encrypt,
    network,
    options,
    theme,
    skin,
    di,
};

const usage =
    \\usage: image --base ISO --sha256 HEX --cache DIR --edition server|desktop
    \\             --version MAJOR.MINOR --variant product|test --root DIR --setup DEB
    \\             --doctor DEB --examples DEB --keyring DEB --update DEB --skin DIR --di FILE
    \\             --docs DEB --verify DEB
    \\             [--theme DEB (desktop)] [--options yes|no (server test image)]
    \\
;

/// Parses `--name value` pairs: base, sha256, cache, edition (server|desktop), version
/// (`MAJOR.MINOR`), variant (product|test), root, setup, doctor, examples, keyring, docs, skin,
/// di; theme on the desktop only.
pub fn parseArgs(argv: []const []const u8) ArgError!Options {
    const raw = try args.pairs(Opt, argv);
    const variant = try args.need(raw.get(.variant));
    const edition = try args.oneOf(pkglist.Edition, try args.need(raw.get(.edition)));
    // MX-13: a test image names its variant, a product image none.
    const is_test = std.mem.eql(u8, variant, "test");
    const given = @as(u8, @intFromBool(raw.get(.encrypt) != null)) +
        @intFromBool(raw.get(.network) != null);
    if (!is_test and given != 0) return error.BadValue;
    if (is_test and given != 2) return error.MissingOption;
    const encrypt: ?bool = if (raw.get(.encrypt)) |e| try yesNo(e) else null;
    const static: ?bool = if (raw.get(.network)) |n| blk: {
        if (std.mem.eql(u8, n, "static")) break :blk true;
        if (std.mem.eql(u8, n, "dhcp")) break :blk false;
        return error.BadValue;
    } else null;
    if ((edition == .desktop) != (raw.get(.theme) != null)) return error.MissingOption;
    // MX-17: the options variant is a server test image's.
    const options = if (raw.get(.options)) |v| try yesNo(v) else false;
    if (raw.get(.options) != null and (!is_test or edition != .server)) return error.BadValue;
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
        .docs = try args.path(try args.need(raw.get(.docs))),
        .verify = try args.path(try args.need(raw.get(.verify))),
        .encrypt = encrypt,
        .static = static,
        .options = options,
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
    const v = try variantOf(arena, o) orelse
        return std.fmt.allocPrint(arena, "zethro-os-{s}-{t}-amd64.iso", .{ o.version, o.edition });
    const name = "zethro-os-{s}-{t}-amd64-test-{s}.iso";
    return std.fmt.allocPrint(arena, name, .{ o.version, o.edition, v });
}

/// MX-13: `<encrypted or plain>-<dhcp or static>` of a test image, `-options` after it for the
/// options variant (MX-17), null for a product image.
pub fn variantOf(arena: std.mem.Allocator, o: Options) !?[]const u8 {
    if (o.variant != .testing) return null;
    const enc = if (o.encrypt.?) "encrypted" else "plain";
    const net = if (o.static.?) "static" else "dhcp";
    const opt = if (o.options) "-options" else "";
    return try std.fmt.allocPrint(arena, "{s}-{s}{s}", .{ enc, net, opt });
}

fn yesNo(s: []const u8) ArgError!bool {
    if (std.mem.eql(u8, s, "yes")) return true;
    if (std.mem.eql(u8, s, "no")) return false;
    return error.BadValue;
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
    _ = @import("partman_custom_test.zig");
    _ = @import("preseed_custom.zig");
    _ = @import("image_pool.zig");
    _ = @import("testimage.zig");
    _ = @import("image_repo.zig");
    _ = epoch_mod;
    _ = @import("fetch_base.zig");
    _ = @import("image_test.zig");
}
