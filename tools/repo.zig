// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `repo` (08-pipeline PB-04, RP-05, RP-06): the `zethro` apt repository and its key.
//! `repo key --dir D` makes a test key (Ed25519, no passphrase) in a fresh GnuPG home `D`
//! and exports its public half beside it; `repo pubkey --key-dir D --out F` exports the
//! public half of a given key; `repo build` writes the pool, `Packages`, `Release` and the
//! `InRelease` gpg signs; `repo verify` runs apt-get on the build machine against the
//! repository, with its key and with another (RP-06).
//!
//! Invariants: gpg, dpkg-deb and apt-get run by argument vector (ZT-03); every path passes
//! the allow-list of `args.zig` (SC-02); a key directory is short enough for gpg-agent's
//! socket; writes stay under the output and work directories (SC-11).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const pkglist = @import("pkglist.zig");

/// The 107 bytes of a Unix socket's path less `/S.gpg-agent.browser`, gpg's longest name.
pub const max_key_dir = 87;
pub const public_name = "zethro-archive-keyring.pgp";

/// `pool/main/<first letter>/<package>/<file>` of a file named `<package>_<version>_<arch>.deb`.
pub fn poolPath(arena: std.mem.Allocator, name: []const u8) ![]const u8 {
    _ = args.path(name) catch return error.BadValue;
    const us = std.mem.indexOfScalar(u8, name, '_') orelse return error.BadValue;
    if (us == 0 or std.mem.indexOfScalar(u8, name, '/') != null) return error.BadValue;
    if (std.mem.count(u8, name, "_") != 2 or !std.mem.endsWith(u8, name, ".deb"))
        return error.BadValue;
    return std.fmt.allocPrint(arena, "pool/main/{c}/{s}/{s}", .{ name[0], name[0..us], name });
}

/// One stanza of `Packages`: the control fields, then where the file is, its size and digest.
pub fn stanza(w: *Io.Writer, control: []const u8, file: []const u8, size: u64, sha: [32]u8) !void {
    try w.print("{s}\nFilename: {s}\nSize: {d}\nSHA256: {x}\n\n", .{
        std.mem.trimEnd(u8, control, "\n"), file, size, &sha,
    });
}

/// `epoch` as RFC 2822 in UTC, the form of a Release file's `Date`.
pub fn date(w: *Io.Writer, epoch: i64) Io.Writer.Error!void {
    const days = [_][]const u8{ "Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed" };
    const months = [_][]const u8{
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    };
    const es: std.time.epoch.EpochSeconds = .{ .secs = @intCast(epoch) };
    const day = es.getEpochDay();
    const yd = day.calculateYearDay();
    const md = yd.calculateMonthDay();
    const ds = es.getDaySeconds();
    try w.print("{s}, {d:0>2} {s} {d} {d:0>2}:{d:0>2}:{d:0>2} UTC", .{
        days[day.day % 7],         md.day_index + 1,     months[md.month.numeric() - 1],
        yd.year,                   ds.getHoursIntoDay(), ds.getMinutesIntoHour(),
        ds.getSecondsIntoMinute(),
    });
}

/// An index named in `Release`, its path below `dists/zethro`.
pub const Index = struct { path: []const u8, size: u64, sha256: [32]u8 };

/// `dists/zethro/Release` of RP-05.
pub fn release(w: *Io.Writer, version: []const u8, epoch: i64, indexes: []const Index) !void {
    try w.print(
        \\Origin: Zethro OS
        \\Label: Zethro OS
        \\Suite: zethro
        \\Codename: zethro
        \\Version: {s}
        \\
    , .{version});
    try w.writeAll("Date: ");
    try date(w, epoch);
    try w.writeAll(
        \\
        \\Architectures: amd64 all
        \\Components: main
        \\Description: Zethro OS packages
        \\SHA256:
        \\
    );
    for (indexes) |i| try w.print(" {x} {d} {s}\n", .{ &i.sha256, i.size, i.path });
}

/// A GnuPG home: absolute, safe characters, no `..`, short enough for the agent's socket.
pub fn keyDir(dir: []const u8) error{BadValue}!void {
    _ = args.path(dir) catch return error.BadValue;
    if (dir[0] != '/' or std.mem.indexOf(u8, dir, "..") != null) return error.BadValue;
    if (dir.len > max_key_dir) return error.BadValue;
}

/// PB-04: the per-build test key, Ed25519, signing only, no passphrase, no expiry.
pub fn genKeyArgv(dir: []const u8) [13][]const u8 {
    return .{
        "gpg",      "--homedir",    dir,     "--batch",         "--pinentry-mode",
        "loopback", "--passphrase", "",      "--quick-gen-key", "Zethro OS test archive key",
        "ed25519",  "sign",         "never",
    };
}

/// RP-05: `InRelease`, `Release` clear-signed with SHA-512.
pub fn signArgv(dir: []const u8, release_path: []const u8, out: []const u8) [11][]const u8 {
    return .{
        "gpg",           "--homedir", dir,  "--batch", "--yes",      "--clearsign",
        "--digest-algo", "SHA512",    "-o", out,       release_path,
    };
}

/// RP-06: apt-get update with its state under `dir` and the one source `dir/zethro.sources`.
pub fn aptArgv(arena: std.mem.Allocator, dir: []const u8, user: []const u8) ![]const []const u8 {
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(arena, &.{ "apt-get", "-q" });
    const opts = [_][2][]const u8{
        .{ "Dir=", "" },                                 .{ "Dir::Etc=", "/etc/apt" },
        .{ "Dir::Etc::SourceList=", "/zethro.sources" }, .{ "Dir::State=", "/state" },
        .{ "Dir::State::status=", "/status" },           .{ "Dir::Cache=", "/cache" },
        .{ "Dir::Log=", "/log" },
    };
    for (opts) |o| try argv.appendSlice(arena, &.{
        "-o", try std.fmt.allocPrint(arena, "{s}{s}{s}", .{ o[0], dir, o[1] }),
    });
    try argv.appendSlice(arena, &.{
        "-o",     "Dir::Etc::SourceParts=-",
        "-o",     "Debug::NoLocking=1",
        "-o",     try std.fmt.allocPrint(arena, "APT::Sandbox::User={s}", .{user}),
        "update",
    });
    return argv.items;
}

/// RP-06: the repository at `repo` as a `file:` source, signed by `key`.
pub fn checkSource(w: *Io.Writer, repo: []const u8, key: []const u8) Io.Writer.Error!void {
    try w.print(
        "Types: deb\nURIs: file:{s}\nSuites: zethro\nComponents: main\nSigned-By: {s}\n",
        .{ repo, key },
    );
}

pub fn main(init: std.process.Init) !u8 {
    return @import("repo_cmd.zig").main(init);
}

test {
    _ = @import("repo_test.zig");
    _ = @import("repo_cmd.zig");
}
