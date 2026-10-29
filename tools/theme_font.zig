// SPDX-License-Identifier: BSD-2-Clause
//! The wordmark's font, from the pool, never from the build machine (04-desktop BT-04): the
//! `fonts-inter` package is checked against its SHA-256 in `conf/packages/pool.lock` before it
//! is read (SC-07), `Inter-Medium.otf` is taken out of its `data.tar.xz` in memory, and a
//! fontconfig file names the one directory it is written to.
//!
//! Invariants: nothing of the package but that one file is written; the package's bytes are
//! read only after the digest matched.

const std = @import("std");
const Io = std.Io;
const poollock = @import("poollock.zig");

pub const package = "fonts-inter";
/// The file inside the package (V, `dpkg-deb -c` of 4.1+ds-1).
pub const member = "./usr/share/fonts/opentype/inter/Inter-Medium.otf";
pub const max_deb = 64 * 1024 * 1024;
const max_font = 8 * 1024 * 1024;

pub const Error = error{ NotAr, NoDataMember, BadChecksum, NotInLock, FontMissing };

/// The member `name` of an `ar` archive, a slice of `ar`.
pub fn arMember(ar: []const u8, name: []const u8) Error![]const u8 {
    const magic = "!<arch>\n";
    if (!std.mem.startsWith(u8, ar, magic)) return error.NotAr;
    var at: usize = magic.len;
    while (at + 60 <= ar.len) {
        const h = ar[at..][0..60];
        if (!std.mem.eql(u8, h[58..60], "`\n")) return error.NotAr;
        const field = std.mem.trimEnd(u8, h[48..58], " ");
        const size = std.fmt.parseUnsigned(usize, field, 10) catch return error.NotAr;
        const start = at + 60;
        if (size > ar.len - start) return error.NotAr;
        const member_name = std.mem.trimEnd(u8, std.mem.trimEnd(u8, h[0..16], " "), "/");
        if (std.mem.eql(u8, member_name, name)) return ar[start..][0..size];
        at = start + size + size % 2;
    }
    return error.NoDataMember;
}

/// The package's bytes match the SHA-256 of its entry in the lock.
pub fn checkDeb(gpa: std.mem.Allocator, lock_text: []const u8, deb: []const u8) !void {
    var line_no: usize = 0;
    const lock = try poollock.parse(gpa, lock_text, &line_no);
    defer lock.deinit(gpa);
    for (lock.entries) |e| {
        if (!std.mem.eql(u8, e.package, package)) continue;
        var digest: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(deb, &digest, .{});
        if (!std.mem.eql(u8, &digest, &e.sha256)) return error.BadChecksum;
        return;
    }
    return error.NotInLock;
}

/// `Inter-Medium.otf` out of the package's `data.tar.xz`.
pub fn interMedium(gpa: std.mem.Allocator, deb: []const u8) ![]u8 {
    var input: Io.Reader = .fixed(try arMember(deb, "data.tar.xz"));
    var xz = try std.compress.xz.Decompress.init(&input, gpa, &.{});
    defer xz.deinit();
    var name_buf: [std.fs.max_path_bytes]u8 = undefined;
    var link_buf: [std.fs.max_path_bytes]u8 = undefined;
    var it: std.tar.Iterator = .init(&xz.reader, .{
        .file_name_buffer = &name_buf,
        .link_name_buffer = &link_buf,
    });
    while (try it.next()) |file| {
        if (file.kind != .file or !std.mem.eql(u8, file.name, member)) continue;
        if (file.size > max_font) return error.FontMissing;
        var out: Io.Writer.Allocating = .init(gpa);
        errdefer out.deinit();
        try it.streamRemaining(file, &out.writer);
        return out.toOwnedSlice();
    }
    return error.FontMissing;
}

/// A fontconfig file that names `dir` alone, with its cache inside it.
pub fn fontsConf(w: *Io.Writer, dir: []const u8) Io.Writer.Error!void {
    try w.print(
        \\<?xml version="1.0"?>
        \\<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
        \\<!-- 04-desktop BT-04: the wordmark's font alone, for tools/theme.zig. -->
        \\<fontconfig>
        \\  <dir>{s}</dir>
        \\  <cachedir>{s}/cache</cachedir>
        \\</fontconfig>
        \\
    , .{ dir, dir });
}

const testing = std.testing;

/// An `ar` member header: name, time, owner, group, mode, size in decimal, the magic.
fn header(comptime name: []const u8, comptime size: usize) []const u8 {
    const fields = .{ name, "0", "0", "0", "100644", size };
    return std.fmt.comptimePrint("{s: <16}{s: <12}{s: <6}{s: <6}{s: <8}{d: <10}`\n", fields);
}

test "arMember finds a member by name; a missing one or a non-archive is refused" {
    const ar = comptime "!<arch>\n" ++ header("debian-binary", 4) ++ "2.0\n" ++
        header("data.tar.xz", 3) ++ "abc\n";
    try testing.expectEqualStrings("abc", try arMember(ar, "data.tar.xz"));
    try testing.expectEqualStrings("2.0\n", try arMember(ar, "debian-binary"));
    try testing.expectError(error.NoDataMember, arMember(ar, "control.tar.xz"));
    try testing.expectError(error.NotAr, arMember("PK\x03\x04", "data.tar.xz"));
    // A size that runs past the end.
    const cut = comptime "!<arch>\n" ++ header("data.tar.xz", 9) ++ "abc";
    try testing.expectError(error.NotAr, arMember(cut, "data.tar.xz"));
}

test "checkDeb: the digest of the lock's entry, nothing else" {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("package bytes", &digest, .{});
    const lock = try std.fmt.allocPrint(testing.allocator,
        \\Package: fonts-inter
        \\Version: 4.1+ds-1
        \\Filename: pool/main/f/fonts-inter/fonts-inter_4.1+ds-1_all.deb
        \\Size: 13
        \\SHA256: {x}
        \\Edition: desktop
        \\
    , .{&digest});
    defer testing.allocator.free(lock);
    try checkDeb(testing.allocator, lock, package, "package bytes");
    const other_bytes = checkDeb(testing.allocator, lock, package, "other bytes");
    try testing.expectError(error.BadChecksum, other_bytes);
    // BT-02: the package is named; another one's entry does not serve.
    const dejavu = checkDeb(testing.allocator, lock, dejavu_package, "package bytes");
    try testing.expectError(error.NotInLock, dejavu);
    const other = "Package: curl\nVersion: 1\nFilename: pool/main/c/curl/curl_1_amd64.deb\n" ++
        "Size: 1\nSHA256: 0000000000000000000000000000000000000000000000000000000000000000\n";
    const not_in = checkDeb(testing.allocator, other, package, "package bytes");
    try testing.expectError(error.NotInLock, not_in);
}

test "mkfontArgv: grub-mkfont at 16 pixels, by argument vector (BT-02)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const argv = try mkfontArgv(a.allocator(), "f/DejaVuSans.ttf", "g/dejavu-sans-16.pf2");
    const want = [_][]const u8{
        "grub-mkfont", "-s", "16", "-o", "g/dejavu-sans-16.pf2", "f/DejaVuSans.ttf",
    };
    try testing.expectEqual(want.len, argv.len);
    for (want, argv) |w, g| try testing.expectEqualStrings(w, g);
}

test "dejavuSans from the pool's package (build machine; skipped without the cache)" {
    const path = "/store/zethro/cache/archive/pool/fonts-dejavu-core_2.37-8_all.deb";
    const limit: Io.Limit = .limited(max_deb);
    const deb = Io.Dir.cwd().readFileAlloc(testing.io, path, testing.allocator, limit) catch
        return error.SkipZigTest;
    defer testing.allocator.free(deb);
    const font = try member(testing.allocator, deb, dejavu_member);
    defer testing.allocator.free(font);
    // V, dpkg-deb -c: 759720 bytes, a TrueType font.
    try testing.expectEqual(@as(usize, 759720), font.len);
    try testing.expectEqualSlices(u8, &.{ 0, 1, 0, 0 }, font[0..4]);
}

test "fontsConf names the one directory and its cache" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try fontsConf(&out.writer, "/tmp/x/fonts");
    try testing.expect(std.mem.indexOf(u8, out.written(), "<dir>/tmp/x/fonts</dir>") != null);
    const cache = "<cachedir>/tmp/x/fonts/cache</cachedir>";
    try testing.expect(std.mem.indexOf(u8, out.written(), cache) != null);
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, out.written(), "<dir>"));
    try testing.expect(std.mem.indexOf(u8, out.written(), "<include") == null);
}

test "interMedium from the pool's package (build machine; skipped without the cache)" {
    const path = "/store/zethro/cache/fetch/fonts-inter_4.1+ds-1_all.deb";
    const cwd = Io.Dir.cwd();
    const limit: Io.Limit = .limited(max_deb);
    const deb = cwd.readFileAlloc(testing.io, path, testing.allocator, limit) catch
        return error.SkipZigTest;
    defer testing.allocator.free(deb);
    const font = try member(testing.allocator, deb, inter_member);
    defer testing.allocator.free(font);
    // V, dpkg-deb -c: 627988 bytes, an OpenType font with CFF outlines.
    try testing.expectEqual(@as(usize, 627988), font.len);
    try testing.expectEqualStrings("OTTO", font[0..4]);
}
