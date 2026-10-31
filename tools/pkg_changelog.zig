// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The package changelog of 08-pipeline RP-08: `/usr/share/doc/<name>/changelog`, one entry
//! per release of `conf/releases.zon` up to the package's version, newest first, in Debian's
//! format, dated with the commit date (PB-01).
//!
//! Invariants: a version the file lacks fails the build; the text is ASCII from the file.

const std = @import("std");
const Io = std.Io;

pub const Release = struct { version: []const u8, increments: []const u8 };

fn quoted(line: []const u8, key: []const u8) ?[]const u8 {
    const at = std.mem.indexOf(u8, line, key) orelse return null;
    const rest = line[at + key.len ..];
    return rest[0 .. std.mem.indexOfScalar(u8, rest, '"') orelse return null];
}

/// The releases of `conf/releases.zon`, one `.{ .version = "...", .increments = "..." }` a
/// line, in its order.
pub fn parseReleases(gpa: std.mem.Allocator, zon: []const u8) ![]Release {
    var out: std.ArrayList(Release) = .empty;
    errdefer out.deinit(gpa);
    var lines = std.mem.splitScalar(u8, zon, '\n');
    while (lines.next()) |line| {
        const v = quoted(line, ".version = \"") orelse continue;
        const i = quoted(line, ".increments = \"") orelse return error.BadReleases;
        try out.append(gpa, .{ .version = v, .increments = i });
    }
    return out.toOwnedSlice(gpa);
}

const days = [_][]const u8{ "Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed" };
const months = [_][]const u8{
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
};

/// RFC 5322 date in UTC, as Debian's changelog trailer has it.
fn date(w: *Io.Writer, secs: i64) Io.Writer.Error!void {
    const s: std.time.epoch.EpochSeconds = .{ .secs = @intCast(@max(secs, 0)) };
    const day = s.getEpochDay();
    const yd = day.calculateYearDay();
    const md = yd.calculateMonthDay();
    const t = s.getDaySeconds();
    try w.print("{s}, {d:0>2} {s} {d} {d:0>2}:{d:0>2}:{d:0>2} +0000", .{
        days[day.day % 7],   md.day_index + 1,       months[md.month.numeric() - 1], yd.year,
        t.getHoursIntoDay(), t.getMinutesIntoHour(), t.getSecondsIntoMinute(),
    });
}

/// RP-07: `<version>+t<n>`, the update cell's test version, is its release's.
fn releaseOf(version: []const u8) []const u8 {
    const plus = std.mem.indexOf(u8, version, "+t") orelse return version;
    for (version[plus + 2 ..]) |c| if (!std.ascii.isDigit(c)) return version;
    return if (plus + 2 < version.len) version[0..plus] else version;
}

/// RP-08: the changelog of `name` at `version`.
pub fn changelog(
    w: *Io.Writer,
    name: []const u8,
    version: []const u8,
    releases: []const Release,
    secs: i64,
) !void {
    const release = releaseOf(version);
    const from = for (releases, 0..) |r, i| {
        if (std.mem.eql(u8, r.version, release)) break i;
    } else return error.UnknownRelease;
    for (releases[from..], 0..) |r, i| {
        if (i > 0) try w.writeByte('\n');
        const head = "{s} ({s}) zethro; urgency=medium\n\n  * {s}\n\n";
        try w.print(head, .{ name, if (i == 0) version else r.version, r.increments });
        try w.writeAll(" -- Geo <zethro.nest@gmail.com>  ");
        try date(w, secs);
        try w.writeByte('\n');
    }
}
