// SPDX-License-Identifier: BSD-2-Clause
//! `zig build theme` (04-desktop TH-01): the tree of the package `zethro-theme`, generated
//! from `theme/design.zon` and `theme/terminal.zon` (compiled in) and the SVG sources under
//! `theme/`: GTK themes, the icon theme, the mark, the wallpapers, the greeter's settings and
//! the xfconf defaults of the look.
//!
//! Invariants: writes only below `--out`, which it empties first (SC-11); reads only below
//! `--root`; every path it writes is built from constants and the names of the source files,
//! which `args.name` accepted (SC-02); the same sources give the same bytes (TH-01).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const gen = @import("theme_gen.zig");
const raster = @import("raster.zig");
const boot = @import("theme_boot.zig");
const plymouth = @import("theme_plymouth.zig");
const font = @import("theme_font.zig");

const sheet = gen.sheet;

/// 04 TH-02: the sizes of the icons, the mark and the wallpapers.
pub const icon_sizes = [_]u32{ 16, 22, 24, 32, 48, 64, 128, 256, 512 };
pub const mark_sizes = icon_sizes ++ [_]u32{1024};
pub const wallpaper_sizes = [_][2]u32{
    .{ 3840, 2160 }, .{ 2560, 1440 }, .{ 1920, 1080 }, .{ 1366, 768 },
};

const Opt = enum { root, out, skin, version, @"font-deb" };

pub const Options = struct {
    root: []const u8,
    out: []const u8,
    /// The installer skin of 04 BT-01, written beside the package tree; none without it.
    skin: ?[]const u8 = null,
    /// `MAJOR.MINOR` for the footer of the GRUB theme (sec. 2.1).
    version: []const u8 = "0.0",
    /// BT-04: the pool's `fonts-inter`, required with `skin`, for the wordmark.
    font_deb: ?[]const u8 = null,
};

pub fn parseArgs(argv: []const []const u8) args.Error!Options {
    const raw = try args.pairs(Opt, argv);
    return .{
        .root = try args.path(try args.need(raw.get(.root))),
        .out = try args.path(try args.need(raw.get(.out))),
        .skin = if (raw.get(.skin)) |p| try args.path(p) else null,
        .version = if (raw.get(.version)) |v| try args.path(v) else "0.0",
        .font_deb = if (raw.get(.@"font-deb")) |p| try args.path(p) else null,
    };
}

const Ctx = struct {
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    src: Io.Dir,
    out: Io.Dir,
    lib: raster.Lib,
    /// `--out` as given, for cairo, which writes by path.
    out_path: []const u8,
    /// `MAJOR.MINOR` of the GRUB footer.
    version: []const u8 = "0.0",
    files: usize = 0,

    fn write(c: *Ctx, path: []const u8, data: []const u8) !void {
        if (std.fs.path.dirname(path)) |d| try c.out.createDirPath(c.io, d);
        try c.out.writeFile(c.io, .{ .sub_path = path, .data = data });
        c.files += 1;
    }

    fn text(c: *Ctx, path: []const u8, comptime f: anytype, extra: anytype) !void {
        var buf: Io.Writer.Allocating = .init(c.arena);
        try @call(.auto, f, .{&buf.writer} ++ extra);
        try c.write(path, buf.written());
    }

    fn png(c: *Ctx, path: []const u8, img: raster.Image) !void {
        if (std.fs.path.dirname(path)) |d| try c.out.createDirPath(c.io, d);
        const full = try std.fmt.allocPrintSentinel(c.arena, "{s}/{s}", .{ c.out_path, path }, 0);
        try c.lib.writePng(img, full);
        c.files += 1;
    }

    fn read(c: *Ctx, path: []const u8) ![]const u8 {
        return c.src.readFileAlloc(c.io, path, c.arena, .limited(1 << 20));
    }
};

/// The GTK themes of both variants.
fn themes(c: *Ctx) !void {
    for ([_]gen.Variant{ sheet.variants.dark, sheet.variants.light }) |v| {
        const theme_name = try gen.name(v.name);
        const dir = try std.fmt.allocPrint(c.arena, "usr/share/themes/{s}", .{theme_name});
        try c.text(try join(c, dir, "index.theme"), gen.themeIndex, .{ sheet, v });
        try c.text(try join(c, dir, "gtk-3.0/gtk.css"), gen.gtkCss, .{ sheet, v });
    }
}

/// The icon theme: the sources filled with the dark colours, scalable and at every size.
fn icons(c: *Ctx) !void {
    const base = "usr/share/icons/Zethro";
    try c.write(base ++ "/index.theme", try c.read("theme/icons/index.theme"));
    var dir = try c.src.openDir(c.io, "theme/icons/src", .{ .iterate = true });
    defer dir.close(c.io);
    var names: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(c.io)) |e| {
        if (e.kind != .file or !std.mem.endsWith(u8, e.name, ".svg")) continue;
        try names.append(c.arena, try c.arena.dupe(u8, try args.name(e.name[0 .. e.name.len - 4])));
    }
    // Directory order is the file system's; the output is not.
    std.mem.sort([]const u8, names.items, {}, lessThan);
    for (names.items) |n| {
        const raw = try c.read(try std.fmt.allocPrint(c.arena, "theme/icons/src/{s}.svg", .{n}));
        var filled: Io.Writer.Allocating = .init(c.arena);
        try gen.fillIcon(&filled.writer, raw, sheet.variants.dark);
        const svg = filled.written();
        const scalable = base ++ "/scalable/apps/zethro-{s}.svg";
        try c.write(try std.fmt.allocPrint(c.arena, scalable, .{n}), svg);
        for (icon_sizes) |s| {
            const img = try c.lib.render(c.gpa, svg, s, s);
            defer img.deinit(c.gpa);
            const p = base ++ "/{d}x{d}/apps/zethro-{s}.png";
            try c.png(try std.fmt.allocPrint(c.arena, p, .{ s, s, n }), img);
        }
    }
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

/// The mark, dark and light, at the sizes of `theme/mark/README.md`.
fn mark(c: *Ctx) !void {
    for ([_][]const u8{ "zethro-mark", "zethro-mark-light" }) |m| {
        const svg = try c.read(try std.fmt.allocPrint(c.arena, "theme/mark/{s}.svg", .{m}));
        for (mark_sizes) |s| {
            const img = try c.lib.render(c.gpa, svg, s, s);
            defer img.deinit(c.gpa);
            const p = try std.fmt.allocPrint(c.arena, gen.paths.mark ++ "/{s}-{d}.png", .{ m, s });
            try c.png(p, img);
        }
    }
}

/// Every set at 3840x2160, then reduced with Lanczos-3 to the other sizes (TH-02).
fn wallpapers(c: *Ctx) !void {
    for (1..sheet.wallpaper.sets + 1) |set| {
        const source = "theme/wallpaper/wallpaper-{d}.svg";
        const svg = try c.read(try std.fmt.allocPrint(c.arena, source, .{set}));
        const big = try c.lib.render(c.gpa, svg, wallpaper_sizes[0][0], wallpaper_sizes[0][1]);
        defer big.deinit(c.gpa);
        for (wallpaper_sizes, 0..) |size, i| {
            const img = if (i == 0) big else try raster.lanczos(c.gpa, big, size[0], size[1]);
            defer if (i != 0) img.deinit(c.gpa);
            try c.png(try wallpaperPath(c.arena, set, size), img);
        }
    }
}

/// `usr/share/backgrounds/zethro/<set>/zethro-<set>-<W>x<H>.png` (TH-03).
pub fn wallpaperPath(arena: std.mem.Allocator, set: usize, size: [2]u32) ![]const u8 {
    const p = gen.paths.backgrounds ++ "/{d}/zethro-{d}-{d}x{d}.png";
    return std.fmt.allocPrint(arena, p, .{ set, set, size[0], size[1] });
}

/// An SVG drawn by `f` rendered at `size` to `path` (TH-02).
fn svgPng(c: *Ctx, path: []const u8, size: [2]u32, comptime f: anytype, extra: anytype) !void {
    var buf: Io.Writer.Allocating = .init(c.arena);
    try @call(.auto, f, .{&buf.writer} ++ extra);
    const img = try c.lib.render(c.gpa, buf.written(), size[0], size[1]);
    defer img.deinit(c.gpa);
    try c.png(path, img);
}

/// The GRUB theme in `dir` of `c` (BT-01, BT-03): its text, background, highlight and mark.
fn grubTheme(c: *Ctx, dir: []const u8, mark_png: raster.Image) !void {
    const dark = sheet.variants.dark;
    try c.text(try join(c, dir, "theme.txt"), boot.grubTheme, .{ dark, c.version });
    try svgPng(
        c,
        try join(c, dir, "background.png"),
        boot.grub_background_size,
        boot.grubBackground,
        .{dark},
    );
    try svgPng(c, try join(c, dir, "select_c.png"), .{ 8, 8 }, boot.highlight, .{dark});
    try c.png(try join(c, dir, "mark.png"), mark_png);
}

/// The boot skins of the installed system in the package tree (BT-03): the GRUB theme and the
/// Plymouth theme with one image per arc and the dot of the passphrase field.
fn bootSkins(c: *Ctx) !void {
    const dark = sheet.variants.dark;
    const svg = try c.read("theme/mark/zethro-mark.svg");
    const mark_png = try c.lib.render(c.gpa, svg, 64, 64);
    defer mark_png.deinit(c.gpa);
    try grubTheme(c, boot.paths.grub, mark_png);
    const ply = boot.paths.plymouth;
    try c.text(ply ++ "/zethro.plymouth", plymouth.theme, .{});
    try c.text(ply ++ "/zethro.script", plymouth.script, .{dark});
    for (0..5) |i| {
        const p = try std.fmt.allocPrint(c.arena, ply ++ "/arc{d}.png", .{i + 1});
        try svgPng(c, p, .{ boot.arc_size, boot.arc_size }, boot.arcOnly, .{ svg, i });
    }
    try svgPng(c, ply ++ "/dot.png", .{ boot.dot_size, boot.dot_size }, boot.dot, .{dark});
}

/// The installer skin under `skin` (BT-01): the tree of the second initrd, the image's GRUB
/// theme and the isolinux settings and background. Returns the files written.
fn installerSkin(c: *Ctx, skin: []const u8) !usize {
    const cwd = Io.Dir.cwd();
    try cwd.deleteTree(c.io, skin);
    var dir = try cwd.createDirPathOpen(c.io, skin, .{});
    defer dir.close(c.io);
    var s: Ctx = c.*;
    s.out = dir;
    s.out_path = skin;
    s.files = 0;
    const dark, const light = .{ sheet.variants.dark, sheet.variants.light };
    const svg = try c.read("theme/mark/zethro-mark.svg");
    const light_svg = try c.read("theme/mark/zethro-mark-light.svg");
    try svgPng(&s, "initrd/" ++ boot.paths.banner, boot.banner_size, boot.banner, .{
        light,
        light_svg,
    });
    try svgPng(&s, "initrd/" ++ boot.paths.banner_dark, boot.banner_size, boot.banner, .{
        dark,
        svg,
    });
    try s.text("initrd/" ++ boot.paths.gtkrc_light, boot.gtkrc, .{light});
    try s.text("initrd/" ++ boot.paths.gtkrc_dark, boot.gtkrc, .{dark});
    const mark_png = try c.lib.render(c.gpa, svg, 64, 64);
    defer mark_png.deinit(c.gpa);
    try grubTheme(&s, "grub", mark_png);
    try s.text("isolinux/zethro.cfg", boot.isolinuxSkin, .{dark});
    try svgPng(&s, "isolinux/zethro.png", boot.splash_size, boot.splash, .{ dark, svg });
    return s.files;
}

/// The xfconf defaults of the look, the terminal's scheme file and the greeter's settings.
fn settings(c: *Ctx) !void {
    const xml = gen.paths.xdg ++ "/xfce4/xfconf/xfce-perchannel-xml/";
    try c.text(xml ++ "xsettings.xml", gen.xsettings, .{sheet});
    try c.text(xml ++ "xfce4-terminal.xml", gen.terminalChannel, .{gen.scheme});
    const schemes = "usr/share/xfce4/terminal/colorschemes/";
    try c.text(schemes ++ "zethro.theme", gen.terminalScheme, .{gen.scheme});
    try c.text(gen.paths.greeter, gen.greeter, .{sheet});
}

fn join(c: *Ctx, a: []const u8, b: []const u8) ![]const u8 {
    return std.fmt.allocPrint(c.arena, "{s}/{s}", .{ a, b });
}

/// BT-04: Inter Medium out of the pool's verified package into `<skin>/../fonts`, and
/// fontconfig pointed at that directory alone for this process, before anything is drawn.
fn wordmarkFont(gpa: std.mem.Allocator, arena: std.mem.Allocator, io: Io, o: Options) !void {
    const cwd = Io.Dir.cwd();
    const deb = try cwd.readFileAlloc(io, o.font_deb.?, arena, .limited(font.max_deb));
    const lock = try cwd.readFileAlloc(io, "conf/packages/pool.lock", arena, .limited(1 << 20));
    try font.checkDeb(gpa, lock, deb);
    const otf = try font.interMedium(gpa, deb);
    defer gpa.free(otf);
    const rel = try std.fmt.allocPrint(arena, "{s}/../fonts", .{o.skin.?});
    try cwd.deleteTree(io, rel);
    try cwd.createDirPath(io, rel);
    const dir = try cwd.realPathFileAlloc(io, rel, arena);
    const file = try std.fmt.allocPrint(arena, "{s}/Inter-Medium.otf", .{dir});
    try cwd.writeFile(io, .{ .sub_path = file, .data = otf });
    var conf: Io.Writer.Allocating = .init(arena);
    try font.fontsConf(&conf.writer, dir);
    const conf_path = try std.fmt.allocPrintSentinel(arena, "{s}/fonts.conf", .{dir}, 0);
    try cwd.writeFile(io, .{ .sub_path = conf_path, .data = conf.written() });
    if (setenv("FONTCONFIG_FILE", conf_path, 1) != 0) return error.SetenvFailed;
}

extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;

fn run(gpa: std.mem.Allocator, arena: std.mem.Allocator, io: Io, o: Options) !usize {
    const cwd = Io.Dir.cwd();
    if (o.skin != null) {
        if (o.font_deb == null) return error.FontPackageMissing;
        try wordmarkFont(gpa, arena, io, o);
    }
    try cwd.deleteTree(io, o.out);
    var out = try cwd.createDirPathOpen(io, o.out, .{});
    defer out.close(io);
    var src = try cwd.openDir(io, o.root, .{});
    defer src.close(io);
    var c: Ctx = .{
        .gpa = gpa,
        .arena = arena,
        .io = io,
        .src = src,
        .out = out,
        .lib = try raster.Lib.open(),
        .out_path = o.out,
        .version = o.version,
    };
    try themes(&c);
    try settings(&c);
    try icons(&c);
    try mark(&c);
    try wallpapers(&c);
    try bootSkins(&c);
    const skin_files = if (o.skin) |skin| try installerSkin(&c, skin) else 0;
    return c.files + skin_files;
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [1024]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    const o = parseArgs(argv[1..]) catch |err| {
        try w.print(
            "theme: {t}\nusage: theme --root DIR --out DIR [--skin DIR --font-deb DEB]" ++
                " [--version M.N]\n",
            .{err},
        );
        try w.flush();
        return 2;
    };
    const n = run(init.gpa, arena, init.io, o) catch |err| {
        try w.print("theme: failed: {t}\n", .{err});
        try w.flush();
        return 1;
    };
    try w.print("theme: {d} files in {s}\n", .{ n, o.out });
    try w.flush();
    return 0;
}

test {
    _ = gen;
    _ = raster;
    _ = boot;
    _ = @import("theme_font.zig");
}

const testing = std.testing;

test "parseArgs: root and out, both required, plain paths" {
    const o = try parseArgs(&.{ "--root", ".", "--out", "zig-out/theme" });
    try testing.expectEqualStrings("zig-out/theme", o.out);
    try testing.expectError(error.MissingOption, parseArgs(&.{ "--root", "." }));
    try testing.expectError(error.BadValue, parseArgs(&.{ "--root", ".", "--out", "a,b" }));
}

test "wallpaperPath and the sizes of TH-02, largest first" {
    const p = try wallpaperPath(testing.allocator, 1, .{ 1920, 1080 });
    defer testing.allocator.free(p);
    try testing.expectEqualStrings("usr/share/backgrounds/zethro/1/zethro-1-1920x1080.png", p);
    try testing.expectEqual([2]u32{ 3840, 2160 }, wallpaper_sizes[0]);
    try testing.expectEqual(@as(usize, 4), wallpaper_sizes.len);
    try testing.expectEqual(@as(u32, 1024), mark_sizes[mark_sizes.len - 1]);
}

test "run: the whole tree from the repository's sources (build machine)" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const out = "zig-out/test-theme";
    const skin = "zig-out/test-skin";
    // BT-04: the skin needs the pool's font package, in the cache of the build machine.
    const deb = "/store/zethro/cache/fetch/fonts-inter_4.1+ds-1_all.deb";
    Io.Dir.cwd().access(testing.io, deb, .{}) catch return error.SkipZigTest;
    // BT-02: GRUB's DejaVu Sans, from the pool in the cache.
    const dejavu = "/store/zethro/cache/archive/pool/fonts-dejavu-core_2.37-8_all.deb";
    Io.Dir.cwd().access(testing.io, dejavu, .{}) catch return error.SkipZigTest;
    const opts: Options = .{
        .root = ".",
        .out = out,
        .skin = skin,
        .version = "0.6",
        .font_deb = deb,
        .grub_font_deb = dejavu,
    };
    const n = try run(testing.allocator, arena.allocator(), testing.io, opts);
    // 2 themes x 2 files, 4 settings, the icon index, 17 icons x 10 files, 2 marks x 10 sizes,
    // 2 sets x 4 sizes, the GRUB theme's 5 files with its font and Plymouth's 8; the skin: 2
    // banners, 2 gtkrc, the GRUB theme's 5, isolinux's 2.
    try testing.expectEqual(@as(usize, 4 + 4 + 1 + 17 * 10 + 20 + 8 + 5 + 8 + 11), n);
    var skin_dir = try Io.Dir.cwd().openDir(testing.io, skin, .{});
    defer skin_dir.close(testing.io);
    _ = try skin_dir.statFile(testing.io, "initrd/usr/share/graphics/logo_installer_dark.png", .{});
    _ = try skin_dir.statFile(testing.io, "grub/theme.txt", .{});
    const pf2 = try skin_dir.statFile(testing.io, "grub/dejavu-sans-16.pf2", .{});
    try testing.expect(pf2.size > 1000);
    try Io.Dir.cwd().deleteTree(testing.io, skin);
    const cwd = Io.Dir.cwd();
    var dir = try cwd.openDir(testing.io, out, .{});
    defer dir.close(testing.io);
    const small = "usr/share/backgrounds/zethro/1/zethro-1-1366x768.png";
    const wall = try dir.statFile(testing.io, small, .{});
    try testing.expect(wall.size > 1000);
    _ = try dir.statFile(testing.io, "usr/share/themes/Zethro-Light/gtk-3.0/gtk.css", .{});
    _ = try dir.statFile(testing.io, "usr/share/icons/Zethro/16x16/apps/zethro-zig.png", .{});
    try cwd.deleteTree(testing.io, out);
}
