// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Package lists of 02-base sec. 2 (PK-01, PK-02) in the format of STANDARD PL-01 and PL-02.
//!
//! A line is blank, a `#` comment, `include server.list`, or one package:
//! `name[=version]  # CITATION [text]`. The citation is a requirement ID (`R-NET-02`) or a
//! chapter rule ID (`SS-06`); whether the ID exists is checked by the lint against the
//! documents. Names follow Debian policy 5.6.1, versions Debian policy 5.6.12; anything
//! else is refused (STANDARD ZT-04, SC-02).
//!
//! Invariant: every name, version and citation in a parsed `List` passed its allow-list.

const std = @import("std");

pub const max_field = 128;

pub const Entry = struct {
    name: []const u8,
    version: ?[]const u8,
    citation: []const u8,
    line: usize,
};

/// A parsed list. Entry texts are slices of the source, which must outlive the List.
pub const List = struct {
    entries: []const Entry,
    includes_server: bool,

    pub fn deinit(l: List, gpa: std.mem.Allocator) void {
        gpa.free(l.entries);
    }
};

pub const Edition = enum { server, desktop };

/// The list files an edition installs (PL-02): the desktop list includes `server.list`;
/// `server-only.list` belongs to the server edition alone (06-network SS-06).
pub fn listsOf(edition: Edition) []const []const u8 {
    return switch (edition) {
        .server => &.{ "server.list", "server-only.list" },
        .desktop => &.{"desktop.list"},
    };
}

pub const ParseError = error{
    OutOfMemory,
    BadName,
    BadVersion,
    NoCitation,
    BadCitation,
    BadInclude,
    Duplicate,
};

/// Parses one list file. On error `line_no` holds the line at fault.
pub fn parse(gpa: std.mem.Allocator, text: []const u8, line_no: *usize) ParseError!List {
    var entries: std.ArrayList(Entry) = .empty;
    defer entries.deinit(gpa);
    var includes_server = false;
    var it = std.mem.splitScalar(u8, text, '\n');
    line_no.* = 0;
    while (it.next()) |raw| {
        line_no.* += 1;
        const line = std.mem.trimEnd(u8, raw, " ");
        if (line.len == 0 or line[0] == '#') continue;
        if (std.mem.startsWith(u8, line, "include ")) {
            if (includes_server or !std.mem.eql(u8, line, "include server.list"))
                return error.BadInclude;
            includes_server = true;
            continue;
        }
        const entry = try parseEntry(line, line_no.*);
        for (entries.items) |e| if (std.mem.eql(u8, e.name, entry.name)) return error.Duplicate;
        try entries.append(gpa, entry);
    }
    line_no.* = 0;
    return .{ .entries = try entries.toOwnedSlice(gpa), .includes_server = includes_server };
}

fn parseEntry(line: []const u8, line_no: usize) ParseError!Entry {
    const hash = std.mem.indexOfScalar(u8, line, '#') orelse return error.NoCitation;
    const package = std.mem.trimEnd(u8, line[0..hash], " ");
    const comment = std.mem.trim(u8, line[hash + 1 ..], " ");
    if (comment.len == 0) return error.NoCitation;
    const citation = comment[0 .. std.mem.indexOfScalar(u8, comment, ' ') orelse comment.len];
    if (!validCitation(citation)) return error.BadCitation;
    const eq = std.mem.indexOfScalar(u8, package, '=');
    const name = package[0 .. eq orelse package.len];
    if (!validName(name)) return error.BadName;
    const version = if (eq) |i| package[i + 1 ..] else null;
    if (version) |v| if (!validVersion(v)) return error.BadVersion;
    return .{ .name = name, .version = version, .citation = citation, .line = line_no };
}

/// Package name of Debian policy 5.6.1: `[a-z0-9][a-z0-9+.-]+`.
pub fn validName(s: []const u8) bool {
    if (s.len < 2 or s.len > max_field) return false;
    if (!isLowerAlnum(s[0])) return false;
    for (s[1..]) |c| if (!isLowerAlnum(c) and !in(c, "+.-")) return false;
    return true;
}

fn isLowerAlnum(c: u8) bool {
    return std.ascii.isDigit(c) or std.ascii.isLower(c);
}

fn in(c: u8, set: []const u8) bool {
    return std.mem.indexOfScalar(u8, set, c) != null;
}

fn allOf(s: []const u8, extra: []const u8) bool {
    for (s) |c| if (!std.ascii.isAlphanumeric(c) and !in(c, extra)) return false;
    return true;
}

/// Version of Debian policy 5.6.12: `[epoch:]upstream[-revision]`, upstream starting with a
/// digit; a colon in upstream is refused, a hyphen allowed only when a revision follows.
pub fn validVersion(s: []const u8) bool {
    if (s.len == 0 or s.len > max_field) return false;
    var rest = s;
    if (std.mem.indexOfScalar(u8, rest, ':')) |i| {
        if (i == 0) return false;
        for (rest[0..i]) |c| if (!std.ascii.isDigit(c)) return false;
        rest = rest[i + 1 ..];
    }
    const dash = std.mem.lastIndexOfScalar(u8, rest, '-');
    const upstream = rest[0 .. dash orelse rest.len];
    if (dash) |i| {
        const revision = rest[i + 1 ..];
        if (revision.len == 0 or !allOf(revision, "+.~")) return false;
    }
    if (upstream.len == 0 or !std.ascii.isDigit(upstream[0])) return false;
    return allOf(upstream, if (dash == null) "+.~" else "+.~-");
}

/// `R-AREA-NN` or a chapter rule `XX-NN`.
pub fn validCitation(s: []const u8) bool {
    const id = if (std.mem.startsWith(u8, s, "R-")) s[2..] else s;
    const dash = std.mem.indexOfScalar(u8, id, '-') orelse return false;
    const area, const number = .{ id[0..dash], id[dash + 1 ..] };
    const area_ok = if (id.len == s.len) area.len == 2 else area.len >= 2 and area.len <= 5;
    if (!area_ok or number.len != 2) return false;
    for (area) |c| if (!std.ascii.isUpper(c)) return false;
    for (number) |c| if (!std.ascii.isDigit(c)) return false;
    return true;
}

/// The first package listed in more than one of `lists` (PL-02: nothing is listed twice).
pub fn duplicate(gpa: std.mem.Allocator, lists: []const List) error{OutOfMemory}!?[]const u8 {
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    defer seen.deinit(gpa);
    for (lists) |l| for (l.entries) |e| {
        if (try seen.fetchPut(gpa, e.name, {})) |_| return e.name;
    };
    return null;
}

const testing = std.testing;

/// Comptime text repetition for test inputs (the `**` operator is gone in Zig 0.17).
fn repeat(comptime s: []const u8, comptime n: usize) *const [s.len * n]u8 {
    const text = comptime blk: {
        @setEvalBranchQuota(n + 1000);
        var out: [s.len * n]u8 = undefined;
        for (0..n) |i| @memcpy(out[i * s.len ..][0..s.len], s);
        break :blk out;
    };
    return &text;
}

fn expectParseError(want: ParseError, want_line: usize, text: []const u8) !void {
    var line_no: usize = 0;
    try testing.expectError(want, parse(testing.allocator, text, &line_no));
    try testing.expectEqual(want_line, line_no);
}

test "parse reads packages, versions, citations and the include" {
    var line_no: usize = 0;
    const l = try parse(testing.allocator,
        \\# SPDX-License-Identifier: Apache-2.0
        \\include server.list
        \\
        \\bind9-dnsutils  # R-NET-02 dig, nslookup
        \\fail2ban=1.1.0-8  # SS-06
    , &line_no);
    defer l.deinit(testing.allocator);
    try testing.expect(l.includes_server);
    try testing.expectEqual(@as(usize, 2), l.entries.len);
    try testing.expectEqualStrings("bind9-dnsutils", l.entries[0].name);
    try testing.expect(l.entries[0].version == null);
    try testing.expectEqualStrings("R-NET-02", l.entries[0].citation);
    try testing.expectEqual(@as(usize, 4), l.entries[0].line);
    try testing.expectEqualStrings("1.1.0-8", l.entries[1].version.?);
    try testing.expectEqualStrings("SS-06", l.entries[1].citation);
}

test "parse refuses a line without a valid citation (PL-01)" {
    try expectParseError(error.NoCitation, 1, "curl\n");
    try expectParseError(error.NoCitation, 1, "curl  #\n");
    try expectParseError(error.BadCitation, 2, "wget  # R-NET-02\ncurl  # see 06\n");
    try expectParseError(error.BadCitation, 1, "curl  # r-net-02\n");
}

test "parse refuses bad names, versions, includes and duplicates" {
    try expectParseError(error.BadName, 1, "Curl  # R-NET-02\n");
    try expectParseError(error.BadName, 1, "curl;rm  # R-NET-02\n");
    try expectParseError(error.BadVersion, 1, "curl=  # R-NET-02\n");
    try expectParseError(error.BadVersion, 1, "curl=x1.0  # R-NET-02\n");
    try expectParseError(error.BadInclude, 1, "include desktop.list\n");
    try expectParseError(error.BadInclude, 1, "include ../server.list\n");
    try expectParseError(error.BadInclude, 2, "include server.list\ninclude server.list\n");
    try expectParseError(error.Duplicate, 2, "curl  # R-NET-02\ncurl  # R-NET-02\n");
}

test "names follow Debian policy 5.6.1" {
    for ([_][]const u8{ "g++", "netplan.io", "mtr-tiny", "2ping", "xz-utils" }) |n|
        try testing.expect(validName(n));
    const bad = [_][]const u8{
        "", "a", "-a", ".a", "A", "a_b", "a b", "a/b", repeat("x", max_field + 1),
    };
    for (bad) |n|
        try testing.expect(!validName(n));
}

test "versions follow Debian policy 5.6.12" {
    const good = [_][]const u8{
        "1.0", "1:9.20.26-1~deb13u1", "257.13-1~deb13u1", "2.0~rc1", "1.2-3-4",
    };
    for (good) |v|
        try testing.expect(validVersion(v));
    const bad = [_][]const u8{
        "", "a1.0", "1.0-", ":1.0", "x:1.0", "1.0_1", "1.0 1", "1:a", "1.0-a_b",
    };
    for (bad) |v|
        try testing.expect(!validVersion(v));
}

test "citations are requirement or rule IDs" {
    for ([_][]const u8{ "R-NET-02", "R-SEC-01", "SS-06", "PK-01" }) |c|
        try testing.expect(validCitation(c));
    for ([_][]const u8{ "", "R-NET-2", "R-NET-002", "S-06", "ss-06", "R--01", "SSS-06" }) |c|
        try testing.expect(!validCitation(c));
}

test "editions: desktop includes server, server-only is server's alone" {
    try testing.expectEqual(@as(usize, 2), listsOf(.server).len);
    try testing.expectEqualStrings("server.list", listsOf(.server)[0]);
    try testing.expectEqualStrings("server-only.list", listsOf(.server)[1]);
    try testing.expectEqualStrings("desktop.list", listsOf(.desktop)[0]);
}

test "duplicate finds a package listed in two lists" {
    var n: usize = 0;
    const a = try parse(testing.allocator, "curl  # R-NET-02\nwget  # R-NET-02\n", &n);
    defer a.deinit(testing.allocator);
    const b = try parse(testing.allocator, "fail2ban  # SS-06\n", &n);
    defer b.deinit(testing.allocator);
    const c = try parse(testing.allocator, "wget  # R-NET-02\n", &n);
    defer c.deinit(testing.allocator);
    try testing.expect(try duplicate(testing.allocator, &.{ a, b }) == null);
    try testing.expectEqualStrings("wget", (try duplicate(testing.allocator, &.{ a, b, c })).?);
}
