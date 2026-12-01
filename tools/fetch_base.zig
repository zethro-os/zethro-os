// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The base image's fetch (08-pipeline PB-05, 03-installer sec. 1): `SHA256SUMS` and its
//! signature from the image's directory on `cdimage.debian.org`, the signature checked by
//! gpgv against Debian's CD signing key of the build machine's `debian-role-keys`, then the
//! image, following the host's redirect to a Debian mirror over HTTPS only, checked against
//! the signed digest and the pin of `conf/base.zon`. Each download is a line of the fetch log.
//!
//! Invariants: nothing is renamed into place before its digest matched (SC-07); the signed
//! `SHA256SUMS` is the authority and the mirror only transport; curl and gpgv run by argument
//! vector (ZT-03); writes stay under the cache directory (SC-11).

const std = @import("std");
const Io = std.Io;
const base = @import("base.zig");

pub const role_keys = "/usr/share/keyrings/debian-role-keys.gpg";
/// Debian CD signing key (V, `debian-keyring` 2025.07.26).
pub const cd_key = "DF9B9C49EAA9298432589D76DA87E80D6294BE9B";

/// The hex digest on the line of `sums` that names `name` exactly, or null.
pub fn sumsHex(sums: []const u8, name: []const u8) ?[]const u8 {
    var it = std.mem.splitScalar(u8, sums, '\n');
    while (it.next()) |line| {
        if (line.len != 64 + 2 + name.len or !std.mem.endsWith(u8, line, name)) continue;
        if (!std.mem.eql(u8, line[64..66], "  ")) continue;
        for (line[0..64]) |c| if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return null;
        return line[0..64];
    }
    return null;
}

pub fn gpgvArgv(sign: []const u8, sums: []const u8) [5][]const u8 {
    return .{ "gpgv", "--keyring", role_keys, sign, sums };
}

/// HTTPS only, redirects followed and kept to HTTPS; prints the URL the file came from.
pub fn curlArgv(url: []const u8, out: []const u8) [12][]const u8 {
    return .{
        "curl",      "-fsSL", "--proto",          "=https", "--proto-redir", "=https",
        "--tlsv1.2", "-w",    "%{url_effective}", "-o",     out,             url,
    };
}

/// gpgv's report of a good signature by the CD signing key.
pub fn goodSignature(report: []const u8) bool {
    return std.mem.indexOf(u8, report, "using RSA key " ++ cd_key ++ "\n") != null and
        std.mem.indexOf(u8, report, "gpgv: Good signature from \"Debian CD signing key") != null;
}

/// The URL curl ended at: HTTPS, a host of safe characters, the same path as asked for.
pub fn mirrorOk(effective: []const u8, path: []const u8) bool {
    const scheme = "https://";
    if (!std.mem.startsWith(u8, effective, scheme) or !std.mem.endsWith(u8, effective, path))
        return false;
    const host = effective[scheme.len .. effective.len - path.len];
    if (host.len == 0) return false;
    for (host) |c| if (!std.ascii.isAlphanumeric(c) and c != '.' and c != '-') return false;
    return true;
}

/// One line of the fetch log: UTC time, URL (and the mirror when it differs), size, digest,
/// what it was checked against.
pub fn logLine(
    w: *Io.Writer,
    epoch: i64,
    url: []const u8,
    effective: []const u8,
    size: u64,
    sha: [32]u8,
    against: []const u8,
) Io.Writer.Error!void {
    const es: std.time.epoch.EpochSeconds = .{ .secs = @intCast(epoch) };
    const yd = es.getEpochDay().calculateYearDay();
    const md = yd.calculateMonthDay();
    const ds = es.getDaySeconds();
    try w.print("{d}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}Z  {s}", .{
        yd.year,              md.month.numeric(),      md.day_index + 1,
        ds.getHoursIntoDay(), ds.getMinutesIntoHour(), ds.getSecondsIntoMinute(),
        url,
    });
    if (!std.mem.eql(u8, url, effective)) try w.print(" via {s}", .{effective});
    try w.print("  {d}  {x}  {s}\n", .{ size, &sha, against });
}

/// Appends `line` to `<cache>/fetch/fetch.log`.
pub fn appendLog(io: Io, cache: []const u8, line: []const u8) !void {
    var buf: [256]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/fetch/fetch.log", .{cache});
    const cwd = Io.Dir.cwd();
    try cwd.createDirPath(io, std.fs.path.dirname(path).?);
    var f = try cwd.createFile(io, path, .{ .truncate = false });
    defer f.close(io);
    const st = try f.stat(io);
    try f.writePositionalAll(io, line, st.size);
}

/// The directory of the base image in the cache.
pub fn dir(arena: std.mem.Allocator, cache: []const u8, img: base.Image) ![]const u8 {
    const stem = img.name[0 .. img.name.len - ".iso".len];
    return std.fmt.allocPrint(arena, "{s}/fetch/{s}", .{ cache, stem });
}

test {
    _ = @import("fetch_base_test.zig");
    _ = @import("fetch_base_run.zig");
}
