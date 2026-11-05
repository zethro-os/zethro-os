// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The values of a test image's preseeds (03-installer IN-06), split from `image_build.zig` in
//! D08.2: the per-build key pair and passphrase, the files only a test image carries, and the
//! screens preseed of the screenshot cells (09-testing MX-16).
//!
//! Invariants: the key and the passphrase are generated per build under the cache and enter
//! only the generated test preseed, never a log (ST-06, SC-04); every command by argument
//! vector (SC-05).

const std = @import("std");
const Io = std.Io;
const image = @import("image.zig");
const imagefiles = @import("imagefiles.zig");
const testimage = @import("testimage.zig");
const keyring = @import("keyring.zig");
const runTool = @import("image_tool.zig").runTool;

const max_conf = 1 << 20;

/// IN-06: a fresh key pair per build under `cache/test-key-<edition>-<variant>`, one per test
/// image; the public half answers question 6. An encrypted variant installs with a passphrase
/// generated per build and kept beside the key (09-testing sec. 3, `unlock`), a static one
/// with the address of MX-08 (MX-13); both enter only the generated test preseed. The sudoers
/// entry and, on the desktop, the autologin go to the stage.
pub fn testValues(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    root: Io.Dir,
    o: image.Options,
    stage: []const u8,
) !imagefiles.Test {
    const v = (try image.variantOf(arena, o)).?;
    const dir = try std.fmt.allocPrint(arena, "{s}/test-key-{t}-{s}", .{ o.cache, o.edition, v });
    const key = try join(arena, dir, "id_ed25519");
    const secret = try join(arena, dir, "passphrase");
    const cwd = Io.Dir.cwd();
    try cwd.createDirPath(io, dir);
    for ([_][]const u8{ key, try join(arena, dir, "id_ed25519.pub"), secret }) |p|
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
    const passphrase: ?[]const u8 = if (o.encrypt.?) blk: {
        var bytes: [16]u8 = undefined;
        try io.randomSecure(&bytes);
        const hex = try std.fmt.allocPrint(arena, "{x}", .{&bytes});
        try put(io, secret, hex);
        break :blk hex;
    } else null;
    try put(io, try join(arena, stage, "zethro/90-zethro-test"), testimage.sudoers);
    // 09-testing MX-09: the zethro source naming the runner's file server.
    try put(io, try join(arena, stage, "zethro/zethro-test.sources"), keyring.test_sources);
    if (o.edition == .desktop)
        try put(io, try join(arena, stage, "zethro/90-zethro-test.conf"), testimage.autologin);
    // 09-testing MX-17: the options variant's doctor on the console.
    if (o.options) {
        const unit = try join(arena, stage, "zethro/zethro-test-doctor.service");
        try put(io, unit, testimage.doctor_unit);
    }
    return .{
        .overlay = try root.readFileAlloc(io, "conf/preseed/test.cfg", arena, .limited(max_conf)),
        .key = std.mem.trimEnd(u8, public, "\n"),
        .passphrase = passphrase,
        .static = o.static.?,
        .options = o.options,
    };
}

/// IN-06, 09-testing MX-16: the screens preseed's values: its own overlay, the test key, a
/// plain disk and DHCP, whatever the image's variant.
pub fn screensValues(
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    tv: imagefiles.Test,
) !imagefiles.Test {
    const overlay = "conf/preseed/screens.cfg";
    return .{
        .overlay = try root.readFileAlloc(io, overlay, arena, .limited(max_conf)),
        .key = tv.key,
        .passphrase = null,
        .static = false,
    };
}

/// One preseed of an edition: its test values, its file name's suffix, the common text it
/// starts from.
pub const Variant = struct { tv: ?imagefiles.Test, suffix: []const u8, base: []const u8 };

/// IN-06: a test image's own edition also has the test preseed and, for the screenshot and
/// custom cells, the screens and custom screens preseeds (MX-16), for the keep cells the
/// driven one (MX-20), and for the language cells the language preseed (MX-21). `bases.free`
/// is the common text without partman's answers (H-40).
pub fn addVariants(
    arena: std.mem.Allocator,
    io: Io,
    root: Io.Dir,
    out: *std.ArrayList(Variant),
    tv: imagefiles.Test,
    bases: struct { common: []const u8, free: []const u8 },
) !void {
    const common = bases.common;
    const screens = try screensValues(arena, io, root, tv);
    var custom = screens;
    custom.custom = true;
    var driven = tv;
    driven.driven = true;
    try out.appendSlice(arena, &.{
        .{ .tv = tv, .suffix = "-test", .base = common },
        .{ .tv = screens, .suffix = "-screens", .base = common },
        .{ .tv = custom, .suffix = "-custom-screens", .base = bases.free },
        .{ .tv = driven, .suffix = "-custom-test", .base = bases.free },
        .{ .tv = try languageValues(arena, tv), .suffix = "-language", .base = common },
    });
}

const locale_line = "d-i debian-installer/locale string en_US.UTF-8\n";

/// IN-06, 09-testing MX-21: the language preseed's values, the test values without the locale,
/// so the installer asks the language and the country and nothing else.
pub fn languageValues(arena: std.mem.Allocator, tv: imagefiles.Test) !imagefiles.Test {
    const at = std.mem.indexOf(u8, tv.overlay, locale_line) orelse return error.NoLocaleLine;
    var out = tv;
    out.overlay = try std.mem.concat(arena, u8, &.{
        tv.overlay[0..at],
        tv.overlay[at + locale_line.len ..],
    });
    return out;
}

fn put(io: Io, path: []const u8, data: []const u8) !void {
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = data });
}

fn join(arena: std.mem.Allocator, a: []const u8, b: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "{s}/{s}", .{ a, b });
}

test "the language preseed: the test overlay without the locale line, the rest kept (MX-21)" {
    const a = std.testing.allocator;
    const tv: imagefiles.Test = .{
        .overlay = "d-i a string 1\n" ++ locale_line ++ "d-i b string 2\n",
        .key = "key",
        .passphrase = null,
    };
    const v = try languageValues(a, tv);
    defer a.free(v.overlay);
    try std.testing.expectEqualStrings("d-i a string 1\nd-i b string 2\n", v.overlay);
    try std.testing.expectEqualStrings("key", v.key);
    // An overlay that has lost the line must not pass for one that asks the language.
    try std.testing.expectError(error.NoLocaleLine, languageValues(a, .{
        .overlay = "d-i a string 1\n",
        .key = "key",
        .passphrase = null,
    }));
}
