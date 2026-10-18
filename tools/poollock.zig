// SPDX-License-Identifier: BSD-2-Clause
//! The pool lock of 03-installer IN-07 (`conf/packages/pool.lock`): one stanza per package in
//! the manner of a Debian `Packages` index, fields `Package`, `Version`, `Filename`, `Size`
//! and `SHA256`, stanzas separated by a blank line, `#` comments. The image builder fetches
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
};

/// Parses `text`; on error `line_no` names the line (1-based) where it was found.
pub fn parse(gpa: std.mem.Allocator, text: []const u8, line_no: *usize) ParseError!Lock {
    _ = gpa;
    _ = text;
    line_no.* = 0;
    return error.BadLine;
}

/// True when `name` is a pool path of the archive for `package`: `pool/<component>/<dir>/
/// <source>/<package>_<rest>.deb` in `[A-Za-z0-9+._~-]`, with no empty or dot-only part.
pub fn validFilename(name: []const u8, package: []const u8) bool {
    _ = name;
    _ = package;
    return false;
}

/// The lock in its own format, for the copy on the image.
pub fn write(w: *Io.Writer, entries: []const Entry) Io.Writer.Error!void {
    _ = w;
    _ = entries;
}

/// `SHA256SUMS` in the format of `sha256sum -c`, by flat file name, for `late.sh`.
pub fn writeSums(w: *Io.Writer, entries: []const Entry) Io.Writer.Error!void {
    _ = w;
    _ = entries;
}

const testing = std.testing;

const sample =
    \\# SPDX-License-Identifier: BSD-2-Clause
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
    const head = "Package: a\nVersion: 1\nFilename: pool/main/a/a/a_1_all.deb\nSize: 1\n";
    try expectParseError(error.BadLine, 1, "Package a\n");
    try expectParseError(error.UnknownField, 1, "Origin: x\n");
    try expectParseError(error.RepeatedField, 2, "Package: a\nPackage: b\n");
    try expectParseError(error.MissingField, 5, head);
    try expectParseError(error.BadPackage, 1, "Package: A;rm\n");
    try expectParseError(error.BadVersion, 2, "Package: a\nVersion: 1 2\n");
    try expectParseError(error.BadFilename, 3, "Package: a\nVersion: 1\nFilename: ../a_1.deb\n");
    try expectParseError(error.BadSize, 4, "Package: a\nVersion: 1\n" ++
        "Filename: pool/main/a/a/a_1_all.deb\nSize: -1\n");
    try expectParseError(error.BadSha256, 5, head ++ "SHA256: 00FF\n");
}

test "parse refuses a package twice" {
    const one = "Package: a\nVersion: 1\nFilename: pool/main/a/a/a_1_all.deb\nSize: 1\n" ++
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
