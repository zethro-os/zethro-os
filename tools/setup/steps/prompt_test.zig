// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of the prompt of 05-shell-tools sec. 1 (D10.5): `conf/shell/starship.toml`
//! on one line, user@host, directory and U+276F in accent; the time in the right prompt
//! alone; no character outside ASCII but U+276F, written as its escape.

const std = @import("std");

const testing = std.testing;
const toml = @embedFile("conf_starship");
const accent = "#7B5CD6";

/// The value of a top-level `key = "..."` line, a one-line basic string.
fn value(key: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, toml, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '[') {
            if (line.len > 0) return null;
            continue;
        }
        if (!std.mem.startsWith(u8, line, key) or line.len < key.len + 4) continue;
        const rest = line[key.len..];
        if (!std.mem.startsWith(u8, rest, " = ")) continue;
        return std.mem.trim(u8, rest[3..], "\"");
    }
    return null;
}

test "prompt: one line, user@host, directory, then the character" {
    const format = value("format") orelse return error.NoFormat;
    try testing.expect(std.mem.indexOf(u8, toml, "\"\"\"") == null);
    var at: usize = 0;
    // D10.7: the git branch and state between the directory and the character.
    const order = [_][]const u8{
        "$username", "$hostname", "$directory", "$git_branch", "$git_status", "$character",
    };
    for (order) |m| {
        const i = std.mem.indexOfPos(u8, format, at, m) orelse return error.MissingModule;
        at = i + m.len;
    }
    try testing.expect(std.mem.indexOf(u8, format, "$time") == null);
}

test "prompt: the time in the right prompt alone; no blank line between prompts" {
    try testing.expectEqualStrings("$time", value("right_format") orelse "");
    try testing.expectEqualStrings("false", value("add_newline") orelse "");
}

test "prompt: U+276F in accent, the only character outside ASCII, as its escape" {
    try testing.expect(std.mem.indexOf(u8, toml, "success_symbol = \"[\\u276F](bold " ++
        accent ++ ")\"") != null);
    for (toml) |b| try testing.expect(b < 0x80);
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, toml, i, "\\u")) |at| : (i = at + 2)
        try testing.expectEqualStrings("\\u276F", toml[at..@min(toml.len, at + 6)]);
}
