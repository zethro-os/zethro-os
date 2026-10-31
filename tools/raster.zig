// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! SVG to PNG for the theme (04-desktop TH-02): Debian's librsvg draws an SVG into a cairo
//! image, a Lanczos-3 filter reduces it, cairo writes the PNG. Both libraries are loaded at
//! run time from their Debian sonames (STANDARD LG-01), on the build machine only.
//!
//! Invariants: pixels are cairo's ARGB32, premultiplied, one `u32` each, rows without
//! padding (stride = width * 4, which cairo accepts for ARGB32); the filter works on the
//! premultiplied values, so edges against transparency do not darken; the same SVG and size
//! give the same pixels.

const std = @import("std");

pub const Image = struct {
    width: u32,
    height: u32,
    pixels: []u32,

    pub fn init(gpa: std.mem.Allocator, width: u32, height: u32) !Image {
        const pixels = try gpa.alloc(u32, @as(usize, width) * height);
        @memset(pixels, 0);
        return .{ .width = width, .height = height, .pixels = pixels };
    }

    pub fn deinit(img: Image, gpa: std.mem.Allocator) void {
        gpa.free(img.pixels);
    }
};

const Rect = extern struct { x: f64, y: f64, width: f64, height: f64 };

/// The few calls of librsvg, cairo and GObject the theme needs.
pub const Lib = struct {
    rsvg: std.DynLib,
    cairo: std.DynLib,
    gobject: std.DynLib,
    new_from_data: *const fn ([*]const u8, usize, ?*anyopaque) callconv(.c) ?*anyopaque,
    render_document: *const fn (
        *anyopaque,
        *anyopaque,
        *const Rect,
        ?*anyopaque,
    ) callconv(.c) c_int,
    unref: *const fn (*anyopaque) callconv(.c) void,
    surface_for_data: *const fn ([*]u8, c_int, c_int, c_int, c_int) callconv(.c) ?*anyopaque,
    surface_destroy: *const fn (*anyopaque) callconv(.c) void,
    surface_flush: *const fn (*anyopaque) callconv(.c) void,
    write_png: *const fn (*anyopaque, [*:0]const u8) callconv(.c) c_int,
    create: *const fn (*anyopaque) callconv(.c) ?*anyopaque,
    destroy: *const fn (*anyopaque) callconv(.c) void,

    pub const Error = error{ LibraryMissing, SymbolMissing, BadSvg, RenderFailed, PngFailed };

    pub fn open() Error!Lib {
        var rsvg = try openNamed("librsvg-2.so.2", "librsvg2-2");
        var cairo = try openNamed("libcairo.so.2", "libcairo2");
        var gobject = try openNamed("libgobject-2.0.so.0", "libglib2.0-0t64");
        return .{
            .new_from_data = try find(&rsvg, "rsvg_handle_new_from_data", Lib),
            .render_document = try find(&rsvg, "rsvg_handle_render_document", Lib),
            .unref = try find(&gobject, "g_object_unref", Lib),
            .surface_for_data = try find(&cairo, "cairo_image_surface_create_for_data", Lib),
            .surface_destroy = try find(&cairo, "cairo_surface_destroy", Lib),
            .surface_flush = try find(&cairo, "cairo_surface_flush", Lib),
            .write_png = try find(&cairo, "cairo_surface_write_to_png", Lib),
            .create = try find(&cairo, "cairo_create", Lib),
            .destroy = try find(&cairo, "cairo_destroy", Lib),
            .rsvg = rsvg,
            .cairo = cairo,
            .gobject = gobject,
        };
    }

    /// Draws `svg` scaled to `width` x `height` into a new image.
    pub fn render(l: Lib, gpa: std.mem.Allocator, svg: []const u8, width: u32, height: u32) !Image {
        const img = try Image.init(gpa, width, height);
        errdefer img.deinit(gpa);
        const handle = l.new_from_data(svg.ptr, svg.len, null) orelse return error.BadSvg;
        defer l.unref(handle);
        const surface = try l.wrap(img);
        defer l.surface_destroy(surface);
        const cr = l.create(surface) orelse return error.RenderFailed;
        defer l.destroy(cr);
        const w: f64, const h: f64 = .{ @floatFromInt(width), @floatFromInt(height) };
        const viewport: Rect = .{ .x = 0, .y = 0, .width = w, .height = h };
        if (l.render_document(handle, cr, &viewport, null) == 0) return error.RenderFailed;
        l.surface_flush(surface);
        return img;
    }

    /// Writes `img` as a PNG file at `path`.
    pub fn writePng(l: Lib, img: Image, path: [:0]const u8) !void {
        const surface = try l.wrap(img);
        defer l.surface_destroy(surface);
        if (l.write_png(surface, path.ptr) != 0) return error.PngFailed;
    }

    fn wrap(l: Lib, img: Image) !*anyopaque {
        const argb32 = 0;
        const bytes: [*]u8 = @ptrCast(img.pixels.ptr);
        const w: c_int = @intCast(img.width);
        return l.surface_for_data(bytes, argb32, w, @intCast(img.height), w * 4) orelse
            error.RenderFailed;
    }
};

/// Opens `soname`; when it is absent, says which library and which Debian package
/// (docs/BUILD.md), so a host without it fails with the name, not a bare error.
fn openNamed(comptime soname: [:0]const u8, comptime package: []const u8) Lib.Error!std.DynLib {
    return std.DynLib.open(soname) catch {
        const msg = "raster: {s} not found; install the Debian package {s}\n";
        std.debug.print(msg, .{ soname, package });
        return error.LibraryMissing;
    };
}

fn find(
    lib: *std.DynLib,
    comptime symbol: [:0]const u8,
    comptime L: type,
) Lib.Error!FieldType(L, symbol) {
    return lib.lookup(FieldType(L, symbol), symbol) orelse error.SymbolMissing;
}

/// The type of the field of `Lib` that holds `symbol`.
fn FieldType(comptime L: type, comptime symbol: [:0]const u8) type {
    const map = .{
        .{ "rsvg_handle_new_from_data", "new_from_data" },
        .{ "rsvg_handle_render_document", "render_document" },
        .{ "g_object_unref", "unref" },
        .{ "cairo_image_surface_create_for_data", "surface_for_data" },
        .{ "cairo_surface_destroy", "surface_destroy" },
        .{ "cairo_surface_flush", "surface_flush" },
        .{ "cairo_surface_write_to_png", "write_png" },
        .{ "cairo_create", "create" },
        .{ "cairo_destroy", "destroy" },
    };
    inline for (map) |m| if (comptime std.mem.eql(u8, m[0], symbol)) return @FieldType(L, m[1]);
    @compileError("no field for " ++ symbol);
}

/// Lanczos-3 kernel.
fn kernel(x: f64) f64 {
    const a = 3.0;
    if (x == 0) return 1;
    if (@abs(x) >= a) return 0;
    const px = std.math.pi * x;
    return a * @sin(px) * @sin(px / a) / (px * px);
}

/// The weights of one output position: the first source index and the normalised weights.
const Taps = struct { first: usize, weights: []f64 };

fn taps(gpa: std.mem.Allocator, src_len: u32, dst_len: u32, dst: u32) !Taps {
    const scale = @as(f64, @floatFromInt(src_len)) / @as(f64, @floatFromInt(dst_len));
    const stretch = @max(scale, 1.0);
    const center = (@as(f64, @floatFromInt(dst)) + 0.5) * scale - 0.5;
    const radius = 3.0 * stretch;
    const lo: i64 = @intFromFloat(@floor(center - radius));
    const hi: i64 = @intFromFloat(@ceil(center + radius));
    const first: usize = @intCast(@max(lo, 0));
    const last: usize = @intCast(@min(hi, @as(i64, src_len) - 1));
    const weights = try gpa.alloc(f64, last - first + 1);
    var sum: f64 = 0;
    for (weights, first..) |*w, i| {
        w.* = kernel((@as(f64, @floatFromInt(i)) - center) / stretch);
        sum += w.*;
    }
    for (weights) |*w| w.* /= sum;
    return .{ .first = first, .weights = weights };
}

fn channel(px: u32, c: u5) f64 {
    return @floatFromInt((px >> c) & 0xff);
}

fn pack(v: [4]f64) u32 {
    // Alpha first: no colour above it, so the result stays premultiplied.
    const a = std.math.clamp(@round(v[3]), 0, 255);
    var out: u32 = @as(u32, @intFromFloat(a)) << 24;
    for (0..3) |i| {
        const c = std.math.clamp(@round(v[i]), 0, a);
        out |= @as(u32, @intFromFloat(c)) << @intCast(i * 8);
    }
    return out;
}

/// `src` reduced (or enlarged) to `width` x `height` by a separable Lanczos-3 filter.
pub fn lanczos(gpa: std.mem.Allocator, src: Image, width: u32, height: u32) !Image {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    // Rows first, into a wide intermediate of four channels per pixel.
    const mid = try a.alloc([4]f64, @as(usize, width) * src.height);
    for (0..width) |x| {
        const t = try taps(a, src.width, width, @intCast(x));
        for (0..src.height) |y| {
            var acc: [4]f64 = @splat(0);
            for (t.weights, t.first..) |w, sx| {
                const px = src.pixels[y * src.width + sx];
                for (0..4) |c| acc[c] += w * channel(px, @intCast(c * 8));
            }
            mid[y * width + x] = acc;
        }
    }
    const out = try Image.init(gpa, width, height);
    for (0..height) |y| {
        const t = try taps(a, src.height, height, @intCast(y));
        for (0..width) |x| {
            var acc: [4]f64 = @splat(0);
            for (t.weights, t.first..) |w, sy| {
                for (0..4) |c| acc[c] += w * mid[sy * width + x][c];
            }
            out.pixels[y * width + x] = pack(acc);
        }
    }
    return out;
}

const testing = std.testing;

test "lanczos: a flat image stays flat at every size" {
    const src = try Image.init(testing.allocator, 64, 36);
    defer src.deinit(testing.allocator);
    @memset(src.pixels, 0xFF7B5CD6);
    for ([_][2]u32{ .{ 32, 18 }, .{ 23, 13 }, .{ 64, 36 }, .{ 1, 1 } }) |size| {
        const out = try lanczos(testing.allocator, src, size[0], size[1]);
        defer out.deinit(testing.allocator);
        for (out.pixels) |p| try testing.expectEqual(@as(u32, 0xFF7B5CD6), p);
    }
}

test "lanczos: a left-to-right ramp stays a ramp, premultiplied stays premultiplied" {
    const src = try Image.init(testing.allocator, 96, 8);
    defer src.deinit(testing.allocator);
    for (0..8) |y| for (0..96) |x| {
        const v: u32 = @intCast(x * 255 / 95);
        src.pixels[y * 96 + x] = 0xFF000000 | v << 16 | v << 8 | v;
    };
    const out = try lanczos(testing.allocator, src, 32, 4);
    defer out.deinit(testing.allocator);
    var last: u32 = 0;
    for (0..32) |x| {
        const v = out.pixels[x] & 0xff;
        try testing.expect(v + 1 >= last);
        last = v;
    }
    const half = try Image.init(testing.allocator, 8, 8);
    defer half.deinit(testing.allocator);
    @memset(half.pixels, 0x80404040);
    const small = try lanczos(testing.allocator, half, 3, 3);
    defer small.deinit(testing.allocator);
    for (small.pixels) |p| try testing.expect((p & 0xff) <= p >> 24);
}

test "taps: the weights of a position add up to one" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    for ([_][2]u32{ .{ 3840, 2560 }, .{ 3840, 1366 }, .{ 10, 30 } }) |p| {
        const t = try taps(arena.allocator(), p[0], p[1], p[1] / 2);
        var sum: f64 = 0;
        for (t.weights) |w| sum += w;
        try testing.expectApproxEqAbs(@as(f64, 1), sum, 1e-9);
    }
}

test "render: librsvg draws an SVG, opaque red where the rectangle is (build machine)" {
    const lib = try Lib.open();
    const svg =
        \\<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 4 4">
        \\<rect x="0" y="0" width="2" height="4" fill="#FF0000"/></svg>
    ;
    const img = try lib.render(testing.allocator, svg, 8, 8);
    defer img.deinit(testing.allocator);
    try testing.expectEqual(@as(u32, 0xFFFF0000), img.pixels[0]);
    try testing.expectEqual(@as(u32, 0), img.pixels[7]);
    try testing.expectError(error.BadSvg, lib.render(testing.allocator, "not svg", 4, 4));
}
