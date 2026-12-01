// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The pool lock of 03-installer IN-07 (`conf/packages/pool.lock`): one stanza per package in
//! the manner of a Debian `Packages` index, fields `Package`, `Version`, `Filename`, `Size`
//! and `SHA256`, and `Edition` on an entry only one edition's resolution needs, stanzas
//! separated by a blank line, `#` comments. The image builder fetches
//! and checks the files it names (08-pipeline sec. 2 step 2); `zethro-setup` checks the pool
//! copied to the installed system against it before installing anything (SC-03).
//!
//! Invariants: every field of a parsed `Lock` passed its allow-list (SC-02): the package name
//! and version by `pkglist.zig`, the file name as a pool path of the archive whose last part
//! names the package, the size as a bounded integer, the digest as 64 lower-case hex digits.

const std = @import("std");
const Io = std.Io;
const pkglist = @import("pkglist.zig");

pub const max_entries = 4096;
pub const max_size = 1 << 30;
pub const max_filename = 160;

pub const Entry = struct {
    package: []const u8,
    version: []const u8,
    /// Path below the mirror, `pool/<component>/...`.
    filename: []const u8,
    size: u64,
    sha256: [32]u8,
    /// The one edition that needs the entry; null for both (IN-07).
    edition: ?pkglist.Edition = null,

    /// The file's name in a flat pool directory.
    pub fn basename(e: Entry) []const u8 {
        return std.fs.path.basename(e.filename);
    }
};

/// A parsed lock; slices borrow from the parsed text, `entries` from `gpa`.
pub const Lock = struct {
    entries: []const Entry,

    pub fn deinit(l: Lock, gpa: std.mem.Allocator) void {
        gpa.free(l.entries);
    }
};

pub const ParseError = error{
    OutOfMemory,
    BadLine,
    UnknownField,
    RepeatedField,
    MissingField,
    BadPackage,
    BadVersion,
    BadFilename,
    BadSize,
    BadSha256,
    TooMany,
    Duplicate,
    BadEdition,
};

/// Parses `text`; on error `line_no` names the line (1-based) where it was found.
pub fn parse(gpa: std.mem.Allocator, text: []const u8, line_no: *usize) ParseError!Lock {
    var entries: std.ArrayList(Entry) = .empty;
    errdefer entries.deinit(gpa);
    var cur: Partial = .{};
    var it = std.mem.splitScalar(u8, text, '\n');
    line_no.* = 0;
    while (it.next()) |line| {
        line_no.* += 1;
        if (line.len > 0 and line[0] == '#') continue;
        if (line.len == 0) {
            if (cur.any()) try add(gpa, &entries, try cur.finish());
            cur = .{};
            continue;
        }
        try cur.field(line);
    }
    if (cur.any()) try add(gpa, &entries, try cur.finish());
    return .{ .entries = try entries.toOwnedSlice(gpa) };
}

fn add(gpa: std.mem.Allocator, entries: *std.ArrayList(Entry), e: Entry) ParseError!void {
    for (entries.items) |o| if (std.mem.eql(u8, o.package, e.package)) return error.Duplicate;
    if (entries.items.len == max_entries) return error.TooMany;
    try entries.append(gpa, e);
}

/// The entries an image of `edition` carries: those of both editions and its own.
pub fn forEdition(
    arena: std.mem.Allocator,
    entries: []const Entry,
    edition: pkglist.Edition,
) ![]const Entry {
    var out: std.ArrayList(Entry) = .empty;
    for (entries) |e| {
        if (e.edition == null or e.edition.? == edition) try out.append(arena, e);
    }
    return out.items;
}

const Field = enum { Package, Version, Filename, Size, SHA256, Edition };

/// A stanza being read: each field once, each checked as it arrives.
const Partial = struct {
    package: ?[]const u8 = null,
    version: ?[]const u8 = null,
    filename: ?[]const u8 = null,
    size: ?u64 = null,
    sha256: ?[32]u8 = null,
    edition: ?pkglist.Edition = null,

    fn any(p: Partial) bool {
        return p.package != null or p.version != null or p.filename != null or
            p.size != null or p.sha256 != null;
    }

    fn field(p: *Partial, line: []const u8) ParseError!void {
        const sep = std.mem.indexOf(u8, line, ": ") orelse return error.BadLine;
        const name = std.meta.stringToEnum(Field, line[0..sep]) orelse return error.UnknownField;
        const value = line[sep + 2 ..];
        switch (name) {
            .Package => {
                if (p.package != null) return error.RepeatedField;
                if (!pkglist.validName(value)) return error.BadPackage;
                p.package = value;
            },
            .Version => {
                if (p.version != null) return error.RepeatedField;
                if (!pkglist.validVersion(value)) return error.BadVersion;
                p.version = value;
            },
            .Filename => {
                if (p.filename != null) return error.RepeatedField;
                if (!validFilename(value, p.package orelse "")) return error.BadFilename;
                p.filename = value;
            },
            .Size => {
                if (p.size != null) return error.RepeatedField;
                const n = std.fmt.parseUnsigned(u64, value, 10) catch return error.BadSize;
                if (n == 0 or n > max_size) return error.BadSize;
                p.size = n;
            },
            .SHA256 => {
                if (p.sha256 != null) return error.RepeatedField;
                p.sha256 = hex32(value) orelse return error.BadSha256;
            },
            .Edition => {
                if (p.edition != null) return error.RepeatedField;
                p.edition = std.meta.stringToEnum(pkglist.Edition, value) orelse
                    return error.BadEdition;
            },
        }
    }

    fn finish(p: Partial) ParseError!Entry {
        return .{
            .package = p.package orelse return error.MissingField,
            .version = p.version orelse return error.MissingField,
            .filename = p.filename orelse return error.MissingField,
            .size = p.size orelse return error.MissingField,
            .sha256 = p.sha256 orelse return error.MissingField,
            .edition = p.edition,
        };
    }
};

/// 64 lower-case hex digits as bytes, or null.
fn hex32(s: []const u8) ?[32]u8 {
    if (s.len != 64) return null;
    for (s) |c| if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return null;
    var out: [32]u8 = undefined;
    _ = std.fmt.hexToBytes(&out, s) catch return null;
    return out;
}

const components = [_][]const u8{ "main", "contrib", "non-free", "non-free-firmware" };

/// True when `name` is a pool path of the archive for `package`: `pool/<component>/<dir>/
/// <source>/<package>_<rest>.deb` in `[A-Za-z0-9+._~-]`, with no empty or dot-only part.
pub fn validFilename(name: []const u8, package: []const u8) bool {
    if (name.len > max_filename or !std.mem.endsWith(u8, name, ".deb")) return false;
    var parts = std.mem.splitScalar(u8, name, '/');
    var n: usize = 0;
    var last: []const u8 = "";
    while (parts.next()) |part| : (n += 1) {
        if (part.len == 0 or std.mem.allEqual(u8, part, '.')) return false;
        for (part) |c| if (!std.ascii.isAlphanumeric(c) and
            std.mem.indexOfScalar(u8, "+._~-", c) == null) return false;
        if (n == 0 and !std.mem.eql(u8, part, "pool")) return false;
        if (n == 1 and !oneOf(part, &components)) return false;
        last = part;
    }
    if (n != 5 or package.len == 0) return false;
    return std.mem.startsWith(u8, last, package) and last.len > package.len and
        last[package.len] == '_';
}

fn oneOf(s: []const u8, set: []const []const u8) bool {
    for (set) |x| if (std.mem.eql(u8, s, x)) return true;
    return false;
}

/// The lock in its own format, for the copy on the image.
pub fn write(w: *Io.Writer, entries: []const Entry) Io.Writer.Error!void {
    try w.writeAll("# Pool of 03-installer IN-07, as built into this image.\n");
    for (entries) |e| try w.print(
        "\nPackage: {s}\nVersion: {s}\nFilename: {s}\nSize: {d}\nSHA256: {x}\n",
        .{ e.package, e.version, e.filename, e.size, &e.sha256 },
    );
}

/// `SHA256SUMS` in the format of `sha256sum -c`, by flat file name, for `late.sh`.
pub fn writeSums(w: *Io.Writer, entries: []const Entry) Io.Writer.Error!void {
    for (entries) |e| try w.print("{x}  {s}\n", .{ &e.sha256, e.basename() });
}

const testing = std.testing;

const sample =
    \\# SPDX-License-Identifier: Apache-2.0
    \\# Pool of 03-installer IN-07.
    \\
    \\Package: systemd-resolved
    \\Version: 257.13-1~deb13u1
    \\Filename: pool/main/s/systemd/systemd-resolved_257.13-1~deb13u1_amd64.deb
    \\Size: 300716
    \\SHA256: 6f1c8b2c6f1c8b2c6f1c8b2c6f1c8b2c6f1c8b2c6f1c8b2c6f1c8b2c6f1c8b2c
    \\
    \\Package: firmware-linux
    \\Version: 20250410-2
    \\Filename: pool/non-free-firmware/f/firmware-nonfree/firmware-linux_20250410-2_all.deb
    \\Size: 7264
    \\SHA256: 00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff
    \\
;

fn expectParseError(want: ParseError, want_line: usize, text: []const u8) !void {
    var line_no: usize = 0;
    try testing.expectError(want, parse(testing.allocator, text, &line_no));
    try testing.expectEqual(want_line, line_no);
}

test "parse reads stanzas in order" {
    var line_no: usize = 0;
    const l = try parse(testing.allocator, sample, &line_no);
    defer l.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 2), l.entries.len);
    const e = l.entries[0];
    try testing.expectEqualStrings("systemd-resolved", e.package);
    try testing.expectEqualStrings("257.13-1~deb13u1", e.version);
    try testing.expectEqualStrings("systemd-resolved_257.13-1~deb13u1_amd64.deb", e.basename());
    try testing.expectEqual(@as(u64, 300716), e.size);
    try testing.expectEqual(@as(u8, 0x6f), e.sha256[0]);
    try testing.expectEqualStrings("firmware-linux", l.entries[1].package);
}

test "parse refuses bad fields, missing fields and duplicates" {
    const head = "Package: aa\nVersion: 1\nFilename: pool/main/a/aa/aa_1_all.deb\nSize: 1\n";
    try expectParseError(error.BadLine, 1, "Package a\n");
    try expectParseError(error.UnknownField, 1, "Origin: x\n");
    try expectParseError(error.RepeatedField, 2, "Package: aa\nPackage: bb\n");
    try expectParseError(error.MissingField, 5, head);
    try expectParseError(error.BadPackage, 1, "Package: A;rm\n");
    try expectParseError(error.BadVersion, 2, "Package: aa\nVersion: 1 2\n");
    try expectParseError(error.BadFilename, 3, "Package: aa\nVersion: 1\nFilename: ../aa_1.deb\n");
    try expectParseError(error.BadSize, 4, "Package: aa\nVersion: 1\n" ++
        "Filename: pool/main/a/aa/aa_1_all.deb\nSize: -1\n");
    try expectParseError(error.BadSha256, 5, head ++ "SHA256: 00FF\n");
}

test "an entry may name the one edition that needs it; the image takes its edition's" {
    const one = "Package: aa\nVersion: 1\nFilename: pool/main/a/aa/aa_1_all.deb\nSize: 1\n" ++
        "SHA256: 00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff\n";
    var line_no: usize = 0;
    const l = try parse(testing.allocator, one ++ "Edition: desktop\n\n" ++
        "Package: bb\nVersion: 1\nFilename: pool/main/b/bb/bb_1_all.deb\nSize: 1\n" ++
        "SHA256: 00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff\n" ++
        "Edition: server\n\n" ++
        "Package: cc\nVersion: 1\nFilename: pool/main/c/cc/cc_1_all.deb\nSize: 1\n" ++
        "SHA256: 00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff\n", &line_no);
    defer l.deinit(testing.allocator);
    try testing.expectEqual(pkglist.Edition.desktop, l.entries[0].edition.?);
    try testing.expect(l.entries[2].edition == null);
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const desk = try forEdition(a.allocator(), l.entries, .desktop);
    try testing.expectEqual(@as(usize, 2), desk.len);
    try testing.expectEqualStrings("aa", desk[0].package);
    try testing.expectEqualStrings("cc", desk[1].package);
    const serv = try forEdition(a.allocator(), l.entries, .server);
    try testing.expectEqualStrings("bb", serv[0].package);
    try expectParseError(error.BadEdition, 6, one ++ "Edition: laptop\n");
    try expectParseError(error.RepeatedField, 7, one ++ "Edition: server\nEdition: server\n");
}

test "parse refuses a package twice" {
    const one = "Package: aa\nVersion: 1\nFilename: pool/main/a/aa/aa_1_all.deb\nSize: 1\n" ++
        "SHA256: 00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff\n";
    try expectParseError(error.Duplicate, 12, one ++ "\n" ++ one);
}

test "validFilename: archive pool paths of the named package only" {
    try testing.expect(validFilename("pool/main/c/curl/curl_8.14.1-2_amd64.deb", "curl"));
    const py = "pool/main/libp/libpython3.13/libpython3.13_3.13.5-2_amd64.deb";
    try testing.expect(validFilename(py, "libpython3.13"));
    try testing.expect(!validFilename("pool/main/c/curl/curl_8.14.1-2_amd64.deb", "wget"));
    try testing.expect(!validFilename("pool/main/c/../curl_1_all.deb", "curl"));
    try testing.expect(!validFilename("pool/unknown/c/curl/curl_1_all.deb", "curl"));
    try testing.expect(!validFilename("/pool/main/c/curl/curl_1_all.deb", "curl"));
    try testing.expect(!validFilename("pool/main/c/curl/curl_1_all.udeb", "curl"));
    try testing.expect(!validFilename("pool/main/c/curl/curl_1 all.deb", "curl"));
    try testing.expect(!validFilename("pool/main/c/curl/curl_1_%3a.deb", "curl"));
}

test "write and writeSums round-trip the entries" {
    var line_no: usize = 0;
    const l = try parse(testing.allocator, sample, &line_no);
    defer l.deinit(testing.allocator);
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try write(&out.writer, l.entries);
    const again = try parse(testing.allocator, out.written(), &line_no);
    defer again.deinit(testing.allocator);
    try testing.expectEqual(l.entries.len, again.entries.len);
    try testing.expectEqualStrings(l.entries[1].filename, again.entries[1].filename);
    var sums: Io.Writer.Allocating = .init(testing.allocator);
    defer sums.deinit();
    try writeSums(&sums.writer, l.entries);
    try testing.expectEqualStrings(
        "6f1c8b2c6f1c8b2c6f1c8b2c6f1c8b2c6f1c8b2c6f1c8b2c6f1c8b2c6f1c8b2c" ++
            "  systemd-resolved_257.13-1~deb13u1_amd64.deb\n" ++
            "00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff" ++
            "  firmware-linux_20250410-2_all.deb\n",
        sums.written(),
    );
}
