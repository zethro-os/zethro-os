// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Command-line options of the pipeline tools (`matrix`, `image`): `--name value` pairs and
//! the allow-list checks every value passes before use (STANDARD ZT-04, SC-02).
//!
//! Paths are limited to `[A-Za-z0-9/._+-]` and may not start with `-`, so no value can be read
//! as an option by a tool it is passed to, nor as a separator by QEMU's comma syntax.

const std = @import("std");

pub const Error = error{ UnknownOption, MissingValue, MissingOption, Repeated, BadValue };

/// The values of `--name value` pairs for the options of the enum `Opt`; an option given
/// twice, an unknown one, or one without a value is refused. Values borrow from `args`.
pub fn pairs(comptime Opt: type, args: []const []const u8) Error!std.EnumArray(Opt, ?[]const u8) {
    var raw: std.EnumArray(Opt, ?[]const u8) = .initFill(null);
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const flag = args[i];
        if (!std.mem.startsWith(u8, flag, "--")) return error.UnknownOption;
        const opt = std.meta.stringToEnum(Opt, flag[2..]) orelse return error.UnknownOption;
        if (i + 1 >= args.len) return error.MissingValue;
        if (raw.get(opt) != null) return error.Repeated;
        raw.set(opt, args[i + 1]);
    }
    return raw;
}

pub fn need(value: ?[]const u8) Error![]const u8 {
    return value orelse error.MissingOption;
}

/// `[a-z0-9-]{1,64}`.
pub fn name(s: []const u8) Error![]const u8 {
    if (s.len == 0 or s.len > 64) return error.BadValue;
    for (s) |c| {
        if (!std.ascii.isDigit(c) and !std.ascii.isLower(c) and c != '-') return error.BadValue;
    }
    return s;
}

pub fn path(s: []const u8) Error![]const u8 {
    if (s.len == 0 or s.len > 4096 or s[0] == '-') return error.BadValue;
    for (s) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "/._+-", c) == null)
        return error.BadValue;
    return s;
}

/// Lower-case hex of 32 bytes.
pub fn sha256(s: []const u8) Error![32]u8 {
    var out: [32]u8 = undefined;
    if (s.len != 64) return error.BadValue;
    for (s) |c| if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return error.BadValue;
    _ = std.fmt.hexToBytes(&out, s) catch return error.BadValue;
    return out;
}

pub fn int(comptime T: type, s: []const u8, min: T, max: T) Error!T {
    const n = std.fmt.parseInt(T, s, 10) catch return error.BadValue;
    return if (n < min or n > max) error.BadValue else n;
}

/// A Debian user name: `[a-z_][a-z0-9_-]{0,31}`.
pub fn user(s: []const u8) Error![]const u8 {
    if (s.len == 0 or s.len > 32) return error.BadValue;
    if (!std.ascii.isLower(s[0]) and s[0] != '_') return error.BadValue;
    for (s) |c| if (!std.ascii.isDigit(c) and !std.ascii.isLower(c) and c != '_' and c != '-')
        return error.BadValue;
    return s;
}

/// One of the tags of `E`.
pub fn oneOf(comptime E: type, s: []const u8) Error!E {
    return std.meta.stringToEnum(E, s) orelse error.BadValue;
}

const testing = std.testing;

test "pairs collects values and refuses unknown, repeated and missing ones" {
    const Opt = enum { a, b };
    const raw = try pairs(Opt, &.{ "--a", "1" });
    try testing.expectEqualStrings("1", raw.get(.a).?);
    try testing.expect(raw.get(.b) == null);
    try testing.expectError(error.UnknownOption, pairs(Opt, &.{ "--c", "1" }));
    try testing.expectError(error.UnknownOption, pairs(Opt, &.{ "a", "1" }));
    try testing.expectError(error.Repeated, pairs(Opt, &.{ "--a", "1", "--a", "2" }));
    try testing.expectError(error.MissingValue, pairs(Opt, &.{"--a"}));
}

test "checks refuse what is outside their allow-list" {
    try testing.expectError(error.BadValue, path("/a,b"));
    try testing.expectError(error.BadValue, path("-x"));
    try testing.expectError(error.BadValue, name("A"));
    try testing.expectError(error.BadValue, user("root;id"));
    try testing.expectError(error.BadValue, int(u8, "65", 1, 64));
    try testing.expectError(error.BadValue, oneOf(enum { x }, "y"));
}

/// 05-shell-tools DV-03: what a root-only command says when run without root.
pub fn notRoot(w: *std.Io.Writer, command: []const u8) std.Io.Writer.Error!void {
    try w.print("{s}: run it as root: sudo {s}\n", .{ command, command });
}
