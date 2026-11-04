// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The build of one installer image (08-pipeline sec. 2, steps 1 to 4): read and check the
//! pin and the lists, verify the base image (SC-07), write the stage tree under the cache
//! directory with the pool of `image_pool.zig`, validate every preseed with its consumer
//! (IN-04), and write the image with `xorriso` to a temporary name that is renamed into
//! place when complete (ZT-05).
//!
//! Every tool runs by argument vector (ZT-03). Writes happen only under the cache directory
//! (SC-11); a test image's key pair is made there, only the public half in the image (IN-06).

const std = @import("std");
const identity = @import("setup/identity.zig");
const Io = std.Io;
const image = @import("image.zig");
const imagefiles = @import("imagefiles.zig");
const test_vals = @import("image_test_values.zig");
const keyring = @import("keyring.zig");
const pkglist = @import("pkglist.zig");
const partman = @import("partman.zig");
const base = @import("base.zig");
const sha256 = @import("sha256.zig");
const image_pool = @import("image_pool.zig");
const poollock = @import("poollock.zig");
const upstream = @import("upstream.zig");
const cpio = @import("cpio.zig");
const image_index = @import("image_index.zig");
const image_tool = @import("image_tool.zig");
const runTool = image_tool.runTool;
const epoch = @import("epoch.zig");

const max_conf = 1 << 20;
const max_tool_output = 64 << 20;

/// Builds the image of `o` and reports each step to `w`. Errors name the step that failed.
pub fn run(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    o: image.Options,
) !void {
    var root = try Io.Dir.cwd().openDir(io, o.root, .{});
    defer root.close(io);
    const pin = try base.parse(gpa, arena, try readZ(arena, io, root, "conf/base.zon"));
    if (!try sha256.matches(gpa, io, .cwd(), o.base, o.sha256)) return error.BaseChecksumMismatch;
    try w.print("image: base {s}: SHA-256 verified\n", .{o.base});

    // MX-13: a stage tree per variant, so the eight test images build at once.
    const v = try image.variantOf(arena, o) orelse "product";
    const stage_name = try std.fmt.allocPrint(arena, "stage-{t}-{s}", .{ o.edition, v });
    const stage = try join(arena, o.cache, stage_name);
    const cwd = Io.Dir.cwd();
    try cwd.deleteTree(io, stage);
    for ([_][]const u8{ "preseed", "zethro" }) |sub|
        try cwd.createDirPath(io, try std.fmt.allocPrint(arena, "{s}/{s}", .{ stage, sub }));

    const listing = try runTool(
        gpa,
        arena,
        io,
        w,
        &.{ "xorriso", "-indev", o.base, "-find", "/pool", "-name", "*.deb" },
    );
    var pool = try image.poolNames(arena, listing);
    // IN-07: the image's own pool, in its package repository, installed by stage 1.
    const lock = try image_pool.readLock(gpa, arena, io, root);
    defer lock.deinit(gpa);
    const locked = try poollock.forEdition(arena, lock.entries, o.edition);
    for (locked) |e| try pool.put(arena, e.package, {});
    const test_values = if (o.variant == .testing)
        try test_vals.testValues(gpa, arena, io, w, root, o, stage)
    else
        null;
    const pending = try writePreseeds(gpa, arena, io, root, stage, o, &pool, test_values, w);
    try writeFixed(arena, io, root, stage, o, pin, pending);
    try writeSkin(arena, io, stage, o);
    try stagePool(gpa, arena, io, w, root, stage, o, pin, locked);
    const cache_pool = try join(arena, o.cache, "archive/pool");
    try image_index.write(gpa, arena, io, w, o.base, stage, cache_pool, locked);

    const out = try join(arena, o.cache, try image.outputName(arena, o));
    const part = try std.fmt.allocPrint(arena, "{s}.part", .{out});
    cwd.deleteFile(io, part) catch |err| if (err != error.FileNotFound) return err;
    const maps = try mapsOf(arena, stage, o);
    // PB-01: xorriso takes its own dates from SOURCE_DATE_EPOCH.
    var env = try epoch.withDate(arena, o.environ.?, o.epoch.?);
    const xorriso = try image.xorrisoArgv(arena, o.base, part, &maps, o.epoch);
    _ = try image_tool.runToolEnv(gpa, arena, io, w, xorriso, &env);
    try Io.Dir.rename(cwd, part, cwd, out, io);
    try writeSums(gpa, arena, io, out);
    try w.print("image: {s}\n", .{out});
}

/// What the stage tree and the skin add to the base image.
fn mapsOf(arena: std.mem.Allocator, stage: []const u8, o: image.Options) ![11]image.Map {
    const skin_initrd = "/install.amd/gtk/zethro-skin.cpio";
    return .{
        .{ .from = try join(arena, stage, "preseed"), .to = "/preseed" },
        .{ .from = try join(arena, stage, "zethro"), .to = "/zethro" },
        // IN-07: the pool beside the base's, and the indexes that name both.
        .{ .from = try join(arena, stage, "debian/pool"), .to = "/pool" },
        .{ .from = try join(arena, stage, "dists"), .to = "/dists/trixie" },
        .{ .from = try join(arena, stage, "grub.cfg"), .to = "/boot/grub/grub.cfg" },
        .{ .from = try join(arena, stage, "isolinux.cfg"), .to = "/isolinux/isolinux.cfg" },
        // 03-installer IN-20: the image's label over the base image's.
        .{ .from = try join(arena, stage, "disk-info"), .to = "/.disk/info" },
        // 03-installer IN-12, 04-desktop BT-01: the skin initrd and the boot menus' skins.
        .{ .from = try join(arena, stage, "zethro-skin.cpio"), .to = skin_initrd },
        .{ .from = try join(arena, o.skin, "grub"), .to = "/boot/grub/zethro" },
        .{ .from = try join(arena, o.skin, "isolinux/zethro.png"), .to = "/isolinux/zethro.png" },
        .{ .from = try join(arena, o.skin, "isolinux/zethro.cfg"), .to = "/isolinux/zethro.cfg" },
    };
}

/// The pools (03-installer IN-02, IN-07): the locked packages in the image's repository and
/// the Zethro packages on every image, the upstream archives on a test image.
fn stagePool(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    root: Io.Dir,
    stage: []const u8,
    o: image.Options,
    pin: base.Base,
    locked: []const poollock.Entry,
) !void {
    const testing_image = o.variant == .testing;
    // 02-base UP-04: the upstream archives on a test image.
    const extras = if (testing_image)
        (try upstream.parse(gpa, arena, try readZ(arena, io, root, "conf/upstream.zon"))).archives
    else
        &.{};
    try image_pool.stage(gpa, arena, io, w, .{
        .locked = locked,
        .repo_out = try join(arena, stage, "debian"),
        .cache = o.cache,
        .cache_pool = try join(arena, o.cache, "archive/pool"),
        .mirror = pin.mirror,
        .debs = if (o.theme) |t|
            &.{ o.setup, o.doctor, o.examples, o.keyring, o.update, o.docs, o.verify, t }
        else
            &.{ o.setup, o.doctor, o.examples, o.keyring, o.update, o.docs, o.verify },
        .archives = extras,
        .cache_upstream = try join(arena, o.cache, "archive/upstream"),
        .out = try join(arena, stage, "zethro/pool"),
    });
}

/// 08-pipeline sec. 2 step 6: `<image>.sha256` in sha256sum format beside the image, written
/// to a temporary name and renamed (ZT-05); the matrix verifies the image against it (SC-07).
fn writeSums(gpa: std.mem.Allocator, arena: std.mem.Allocator, io: Io, out: []const u8) !void {
    const digest = try sha256.file(gpa, io, .cwd(), out);
    const name = std.fs.path.basename(out);
    const line = try std.fmt.allocPrint(arena, "{x}  {s}\n", .{ &digest, name });
    const sums = try std.fmt.allocPrint(arena, "{s}.sha256", .{out});
    const tmp = try std.fmt.allocPrint(arena, "{s}.part", .{sums});
    try put(io, tmp, line);
    try Io.Dir.rename(Io.Dir.cwd(), tmp, Io.Dir.cwd(), sums, io);
}

/// The preseed of both editions, and of the image's edition with the test overlay for a test
/// image; each validated by `debconf-set-selections --checkonly`. Returns the pending list.
fn writePreseeds(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    stage: []const u8,
    o: image.Options,
    pool: *const std.StringHashMapUnmanaged(void),
    test_values: ?imagefiles.Test,
    w: *Io.Writer,
) ![]const []const u8 {
    const common = try root.readFileAlloc(io, "conf/preseed/zethro.cfg", arena, .limited(max_conf));
    var pending: []const []const u8 = &.{};
    const boot = [_][]const []const u8{
        try bootList(arena, io, root, "uefi.list", pool),
        try bootList(arena, io, root, "bios.list", pool),
    };
    for ([_]pkglist.Edition{ .server, .desktop }) |edition| {
        const sel = try imagefiles.select(arena, try loadLists(arena, io, root, edition), pool);
        if (edition == o.edition) pending = sel.pending;
        try w.print(
            "image: {t}: {d} packages from the image, {d} pending\n",
            .{ edition, sel.install.len, sel.pending.len },
        );
        // IN-06: a test image's own edition also has the test preseed and, for the
        // screenshot and custom cells, the screens and custom screens preseeds (MX-16), and for
        // the language cells the language preseed (MX-21).
        const Variant = struct { tv: ?imagefiles.Test, suffix: []const u8 };
        const variants: []const Variant = if (test_values) |tv| if (edition == o.edition) &.{
            .{ .tv = null, .suffix = "" },
            .{ .tv = tv, .suffix = "-test" },
            .{ .tv = try test_vals.screensValues(arena, io, root, tv), .suffix = "-screens" },
            .{ .tv = try customValues(arena, io, root, tv), .suffix = "-custom-screens" },
            .{ .tv = try test_vals.languageValues(arena, tv), .suffix = "-language" },
        } else &.{.{ .tv = null, .suffix = "" }} else &.{.{ .tv = null, .suffix = "" }};
        for (variants) |v| for ([_][]const u8{ "uefi", "bios" }, boot) |fw, pkgs| {
            const tv = v.tv;
            var text: Io.Writer.Allocating = .init(arena);
            try imagefiles.preseed(&text.writer, common, edition, fw, sel.install, pkgs, tv);
            const name = try std.fmt.allocPrint(arena, "{s}/preseed/zethro-{t}-{s}{s}.cfg", .{
                stage, edition, fw, v.suffix,
            });
            try Io.Dir.cwd().writeFile(io, .{ .sub_path = name, .data = text.written() });
            _ = try runTool(gpa, arena, io, w, &.{ "debconf-set-selections", "--checkonly", name });
        };
    }
    return pending;
}

/// A firmware's boot loader packages (02-base PK-05); a package missing from the image stops
/// the build, since the boot loader cannot be left for stage 2.
fn bootList(
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    name: []const u8,
    pool: *const std.StringHashMapUnmanaged(void),
) ![]const []const u8 {
    const path = try std.fmt.allocPrint(arena, "conf/packages/{s}", .{name});
    var line_no: usize = 0;
    const text = try root.readFileAlloc(io, path, arena, .limited(max_conf));
    const list = try pkglist.parse(arena, text, &line_no);
    const names = try arena.alloc([]const u8, list.entries.len);
    for (list.entries, names) |e, *n| {
        if (!pool.contains(e.name)) return error.BootLoaderNotOnImage;
        n.* = e.name;
    }
    return names;
}

/// The lists of an edition, the included server list after the edition's own (PL-02).
fn loadLists(
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    edition: pkglist.Edition,
) ![]const pkglist.List {
    var lists: std.ArrayList(pkglist.List) = .empty;
    var names: std.ArrayList([]const u8) = .empty;
    try names.appendSlice(arena, pkglist.listsOf(edition));
    var i: usize = 0;
    while (i < names.items.len) : (i += 1) {
        const path = try std.fmt.allocPrint(arena, "conf/packages/{s}", .{names.items[i]});
        var line_no: usize = 0;
        const list = try pkglist.parse(
            arena,
            try root.readFileAlloc(io, path, arena, .limited(max_conf)),
            &line_no,
        );
        try lists.append(arena, list);
        if (list.includes_server) try names.append(arena, "server.list");
    }
    return lists.items;
}

/// IN-05, IN-08, IN-09, IN-14, IN-15, IN-16: the scripts of the preseed's commands, the
/// partman hook and the Zethro questions.
const preseed_scripts = [_][]const u8{
    "late.sh",    "encrypt.sh",        "disk.sh",         "passphrase.sh", "sshkey.sh",
    "custom.sh",  "cryptboot.sh",      "prepare.sh",      "bootdev.sh",    "options.sh",
    "efiboot.sh", "zethro.templates",  "title.templates", "questions.sh",  "lastnote.sh",
    "cmdline.sh", "country.templates", "summary.sh",      "cryptroot.sh",
};

/// MX-16: the custom cells' preseed, the screens one with question 4 yes.
fn customValues(
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    tv: imagefiles.Test,
) !imagefiles.Test {
    var v = try test_vals.screensValues(arena, io, root, tv);
    v.custom = true;
    return v;
}

/// IN-01, IN-18: each recipe for each firmware, parsed before it enters the image.
fn writeRecipes(arena: std.mem.Allocator, io: Io, root: Io.Dir, stage: []const u8) !void {
    const recipes = [_][2][]const u8{
        .{ "", "partman.recipe" },
        .{ "-custom-plain", "partman-custom-plain.recipe" },
        .{ "-custom-crypto", "partman-custom-crypto.recipe" },
    };
    for (recipes) |rc| {
        const from = try std.fmt.allocPrint(arena, "conf/preseed/{s}", .{rc[1]});
        const source = try root.readFileAlloc(io, from, arena, .limited(max_conf));
        for ([_]partman.Firmware{ .uefi, .bios }) |firmware| {
            const text = try partman.filter(arena, source, firmware);
            _ = try partman.parse(arena, text);
            const to = "{s}/preseed/partman-{t}{s}.recipe";
            try put(io, try std.fmt.allocPrint(arena, to, .{ stage, firmware, rc[0] }), text);
        }
    }
}

/// Boot menus, partition recipes, `late.sh`, the sources file and the pending list.
fn writeFixed(
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    stage: []const u8,
    o: image.Options,
    pin: base.Base,
    pending: []const []const u8,
) !void {
    const menu: imagefiles.Menu = .{
        .edition = o.edition,
        .testing = o.variant == .testing,
        .version = o.version,
    };
    try writeRecipes(arena, io, root, stage);
    for (preseed_scripts) |f| {
        const from = try std.fmt.allocPrint(arena, "conf/preseed/{s}", .{f});
        const data = try root.readFileAlloc(io, from, arena, .limited(max_conf));
        try put(io, try std.fmt.allocPrint(arena, "{s}/preseed/{s}", .{ stage, f }), data);
    }
    // IN-11: the installer's tool.
    const di = try Io.Dir.cwd().readFileAlloc(io, o.di, arena, .limited(max_tool_output));
    try put(io, try join(arena, stage, "zethro/zethro-di"), di);
    var text: Io.Writer.Allocating = .init(arena);
    try imagefiles.grubMenu(&text.writer, menu);
    try put(io, try join(arena, stage, "grub.cfg"), text.written());
    text.clearRetainingCapacity();
    try imagefiles.isolinuxMenu(&text.writer, menu);
    try put(io, try join(arena, stage, "isolinux.cfg"), text.written());
    text.clearRetainingCapacity();
    try imagefiles.sources(&text.writer, pin);
    try put(io, try join(arena, stage, "zethro/debian.sources"), text.written());
    text.clearRetainingCapacity();
    try imagefiles.pendingList(&text.writer, pending);
    try put(io, try join(arena, stage, "zethro/pending.list"), text.written());
    // 03 IN-16: the os-release the late command puts in place, the release the setup
    // package carries.
    text.clearRetainingCapacity();
    try identity.osRelease(&text.writer, try debVersion(o.setup));
    try put(io, try join(arena, stage, "zethro/os-release"), text.written());
    text.clearRetainingCapacity();
    try imagefiles.diskInfo(&text.writer, try debVersion(o.setup), o.edition);
    try put(io, try join(arena, stage, "disk-info"), text.written());
}

/// The version of `<name>_<version>_<arch>.deb`.
pub fn debVersion(path: []const u8) ![]const u8 {
    const file = std.fs.path.basename(path);
    var parts = std.mem.splitScalar(u8, file, '_');
    _ = parts.next() orelse return error.BadPackageName;
    const v = parts.next() orelse return error.BadPackageName;
    if (!pkglist.validVersion(v)) return error.BadPackageName;
    return v;
}

/// IN-12: the skin's `initrd/` packed as the second initrd, sorted, directories first.
fn writeSkin(arena: std.mem.Allocator, io: Io, stage: []const u8, o: image.Options) !void {
    var dir = try Io.Dir.cwd().openDir(io, try join(arena, o.skin, "initrd"), .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(arena);
    defer walker.deinit();
    var entries: std.ArrayList(cpio.Entry) = .empty;
    while (try walker.next(io)) |e| {
        const path = try arena.dupe(u8, e.path);
        switch (e.kind) {
            .directory => try entries.append(arena, .{ .path = path, .data = null }),
            .file => try entries.append(arena, .{
                .path = path,
                .data = try dir.readFileAlloc(io, path, arena, .limited(max_conf)),
            }),
            else => return error.UnexpectedSkinEntry,
        }
    }
    std.mem.sort(cpio.Entry, entries.items, {}, entryLess);
    var out: Io.Writer.Allocating = .init(arena);
    try cpio.write(&out.writer, entries.items);
    try put(io, try join(arena, stage, "zethro-skin.cpio"), out.written());
}

fn entryLess(_: void, a: cpio.Entry, b: cpio.Entry) bool {
    return std.mem.order(u8, a.path, b.path) == .lt;
}

fn readZ(arena: std.mem.Allocator, io: Io, root: Io.Dir, path: []const u8) ![:0]const u8 {
    return root.readFileAllocOptions(io, path, arena, .limited(max_conf), .of(u8), 0);
}

fn put(io: Io, path: []const u8, data: []const u8) !void {
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = data });
}

fn join(arena: std.mem.Allocator, a: []const u8, b: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "{s}/{s}", .{ a, b });
}
