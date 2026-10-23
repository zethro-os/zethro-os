// SPDX-License-Identifier: BSD-2-Clause
//! The build of one installer image (08-pipeline sec. 2, steps 1 to 4): read and check the
//! pin and the lists, verify the base image (SC-07), write the stage tree under the cache
//! directory with the pool of `image_pool.zig`, validate every preseed with its consumer
//! (IN-04), and write the image with `xorriso` to a temporary name that is renamed into
//! place when complete (ZT-05).
//!
//! Every tool runs by argument vector (ZT-03). Writes happen only under the cache directory
//! (SC-11); for a test image (IN-06) the key pair is generated there and only the public half
//! enters the image.

const std = @import("std");
const Io = std.Io;
const image = @import("image.zig");
const imagefiles = @import("imagefiles.zig");
const testimage = @import("testimage.zig");
const pkglist = @import("pkglist.zig");
const partman = @import("partman.zig");
const base = @import("base.zig");
const sha256 = @import("sha256.zig");
const image_pool = @import("image_pool.zig");
const poollock = @import("poollock.zig");
const upstream = @import("upstream.zig");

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

    const stage = try std.fmt.allocPrint(
        arena,
        "{s}/stage-{t}-{t}",
        .{ o.cache, o.edition, o.variant },
    );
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
    const pool = try image.poolNames(arena, listing);
    const pending = try writePreseeds(gpa, arena, io, root, stage, o, &pool, w);
    try writeFixed(arena, io, root, stage, o, pin, pending);
    try stagePool(gpa, arena, io, w, root, stage, o, pin);
    if (o.variant == .testing) try testKey(gpa, arena, io, w, o, stage);

    const out = try std.fmt.allocPrint(
        arena,
        "{s}/{s}",
        .{ o.cache, try image.outputName(arena, o) },
    );
    const part = try std.fmt.allocPrint(arena, "{s}.part", .{out});
    cwd.deleteFile(io, part) catch |err| if (err != error.FileNotFound) return err;
    const maps = [_]image.Map{
        .{ .from = try join(arena, stage, "preseed"), .to = "/preseed" },
        .{ .from = try join(arena, stage, "zethro"), .to = "/zethro" },
        .{ .from = try join(arena, stage, "grub.cfg"), .to = "/boot/grub/grub.cfg" },
        .{ .from = try join(arena, stage, "isolinux.cfg"), .to = "/isolinux/isolinux.cfg" },
    };
    _ = try runTool(gpa, arena, io, w, try image.xorrisoArgv(arena, o.base, part, &maps));
    try Io.Dir.rename(cwd, part, cwd, out, io);
    try writeSums(gpa, arena, io, out);
    try w.print("image: {s}\n", .{out});
}

/// The pool (03-installer IN-02, IN-07): the Zethro packages on every image, the locked
/// packages and the upstream archives on a test image.
fn stagePool(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    root: Io.Dir,
    stage: []const u8,
    o: image.Options,
    pin: base.Base,
) !void {
    const testing_image = o.variant == .testing;
    const lock = if (testing_image) try image_pool.readLock(gpa, arena, io, root) else null;
    defer if (lock) |l| l.deinit(gpa);
    // 02-base UP-04: the upstream archives on a test image.
    const extras = if (testing_image)
        (try upstream.parse(gpa, arena, try readZ(arena, io, root, "conf/upstream.zon"))).archives
    else
        &.{};
    try image_pool.stage(gpa, arena, io, w, .{
        // IN-07: the entries of the image's edition, so stage 2 installs no other's.
        .locked = if (lock) |l| try poollock.forEdition(arena, l.entries, o.edition) else &.{},
        .cache_pool = try join(arena, o.cache, "archive/pool"),
        .mirror = pin.mirror,
        .debs = if (o.theme) |t|
            &.{ o.setup, o.doctor, o.examples, t }
        else
            &.{ o.setup, o.doctor, o.examples },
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

/// The preseed of both editions (product), and of the image's edition with the test overlay
/// for a test image; each validated by `debconf-set-selections --checkonly`. Returns the
/// image edition's pending packages.
fn writePreseeds(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    stage: []const u8,
    o: image.Options,
    pool: *const std.StringHashMapUnmanaged(void),
    w: *Io.Writer,
) ![]const []const u8 {
    const common = try root.readFileAlloc(io, "conf/preseed/zethro.cfg", arena, .limited(max_conf));
    const overlay = try root.readFileAlloc(io, "conf/preseed/test.cfg", arena, .limited(max_conf));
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
        const variants: []const ?[]const u8 = if (o.variant == .testing and edition == o.edition)
            &.{ null, overlay }
        else
            &.{null};
        for (variants) |test_overlay| for ([_][]const u8{ "uefi", "bios" }, boot) |fw, pkgs| {
            var text: Io.Writer.Allocating = .init(arena);
            try imagefiles.preseed(&text.writer, common, edition, sel.install, pkgs, test_overlay);
            const name = try std.fmt.allocPrint(arena, "{s}/preseed/zethro-{t}-{s}{s}.cfg", .{
                stage, edition, fw, if (test_overlay != null) "-test" else "",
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
    const menu: imagefiles.Menu = .{ .edition = o.edition, .testing = o.variant == .testing };
    const recipe = try root.readFileAlloc(
        io,
        "conf/preseed/partman.recipe",
        arena,
        .limited(max_conf),
    );
    for ([_]partman.Firmware{ .uefi, .bios }) |firmware| {
        const text = try partman.filter(arena, recipe, firmware);
        _ = try partman.parse(arena, text);
        try put(
            io,
            try std.fmt.allocPrint(arena, "{s}/preseed/partman-{t}.recipe", .{ stage, firmware }),
            text,
        );
    }
    const late = try root.readFileAlloc(io, "conf/preseed/late.sh", arena, .limited(max_conf));
    try put(io, try join(arena, stage, "preseed/late.sh"), late);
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
}

/// IN-06: a fresh key pair per build under `cache/test-key-<edition>`, so the two test images
/// of one build keep their own pairs, whose public half goes to the
/// image, and the test sudoers entry.
fn testKey(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    o: image.Options,
    stage: []const u8,
) !void {
    const dir = try std.fmt.allocPrint(arena, "{s}/test-key-{t}", .{ o.cache, o.edition });
    const key = try join(arena, dir, "id_ed25519");
    const cwd = Io.Dir.cwd();
    try cwd.createDirPath(io, dir);
    for ([_][]const u8{ key, try join(arena, dir, "id_ed25519.pub") }) |p|
        cwd.deleteFile(io, p) catch |err| if (err != error.FileNotFound) return err;
    _ = try runTool(
        gpa,
        arena,
        io,
        w,
        &.{ "ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "zethro-test", "-f", key },
    );
    const public = try cwd.readFileAlloc(
        io,
        try join(arena, dir, "id_ed25519.pub"),
        arena,
        .limited(4096),
    );
    try put(io, try join(arena, stage, "zethro/test_key.pub"), public);
    try put(io, try join(arena, stage, "zethro/90-zethro-test"), testimage.sudoers);
    if (o.edition == .desktop)
        try put(io, try join(arena, stage, "zethro/90-zethro-test.conf"), testimage.autologin);
}

/// Runs a tool and returns its standard output; a failure shows the tool's standard error,
/// escaped (SC-04), and returns error.ToolFailed.
fn runTool(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    argv: []const []const u8,
) ![]const u8 {
    const res = try std.process.run(gpa, io, .{
        .argv = argv,
        .stdout_limit = .limited(max_tool_output),
        .stderr_limit = .limited(max_tool_output),
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    if (!res.term.success()) {
        try w.print(
            "image: {s} failed ({f}):\n{f}\n",
            .{ argv[0], res.term, std.ascii.hexEscape(res.stderr, .upper) },
        );
        return error.ToolFailed;
    }
    return arena.dupe(u8, res.stdout);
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
