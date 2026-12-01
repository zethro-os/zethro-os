// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The files of 05-shell-tools sec. 2 and 3 that step 4 `shell` writes (03-installer ST-13):
//! the login environment, git's and Midnight Commander's system settings, and the skeleton
//! files of nano and micro, which an administrator who has none also gets.
//!
//! Invariant: a file in a user's home is written only when it is absent, and by the user:
//! root writes, renames and owns nothing below a home.

const std = @import("std");
const step = @import("../step.zig");
const users = @import("../users.zig");

/// ED-04: `EDITOR` and the pip rule, one body per edition.
pub fn profile(c: *step.Ctx) step.Managed {
    return .{
        .path = "etc/profile.d/zethro.sh",
        .rule = "ED-04",
        .body = switch (c.edition) {
            .server => step.body(@embedFile("conf_profile_server")),
            .desktop => step.body(@embedFile("conf_profile_desktop")),
        },
        .validate = shN,
    };
}

fn shN(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "sh", "-n", candidate });
}

/// DV-04, DV-05: git's system file and mc's default skin.
pub const system = [_]step.Managed{
    .{
        .path = "etc/gitconfig",
        .rule = "DV-04",
        .body = step.body(@embedFile("conf_gitconfig")),
        .validate = gitConfig,
    },
    .{
        .path = "etc/mc/skins/default.ini",
        .rule = "DV-05",
        .body = step.body(@embedFile("conf_mc_skin")),
    },
};

fn gitConfig(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "git", "config", "--file", candidate, "--list" });
}

/// ED-01, ED-02: the skeleton files beside `~/.zshrc`.
pub const skel = [_]step.Managed{
    .{ .path = "etc/skel/.nanorc", .rule = "ED-01", .body = step.body(@embedFile("conf_nanorc")) },
    .{
        .path = "etc/skel/.config/micro/settings.json",
        .rule = "ED-02",
        .body = step.body(@embedFile("conf_micro_settings")),
        .comment = .slashes,
    },
    .{
        .path = "etc/skel/.config/micro/colorschemes/zethro.micro",
        .rule = "ED-02",
        .body = step.body(@embedFile("conf_micro_scheme")),
    },
};

/// The path in `admin`'s home of a skeleton file, relative to the root.
pub fn homeCopy(c: *step.Ctx, admin: users.User, m: step.Managed) ![]const u8 {
    const rel = m.path["etc/skel/".len..];
    return std.fmt.allocPrint(c.arena, "{s}/{s}", .{ admin.home[1..], rel });
}

/// Copies `m`'s body, without the header, into `admin`'s home when it is absent there. Root
/// stages the body under `/run`; the directories and the copy are made as the user, so root
/// follows no link of a home and changes no owner there (SH-01, ED-01, ED-02).
pub fn copyHome(c: *step.Ctx, admin: users.User, m: step.Managed) !void {
    const rel = try homeCopy(c, admin, m);
    if (try c.read(rel) != null) return;
    const dir = std.fs.path.dirname(rel).?;
    if (!std.mem.eql(u8, dir, admin.home[1..]))
        _ = try c.must(&.{ "runuser", "-u", admin.name, "--", "mkdir", "-p", try c.abs(dir) });
    const staged = try std.fmt.allocPrint(
        c.arena,
        "run/zethro-setup/skel/{s}",
        .{m.path["etc/skel/".len..]},
    );
    try step.writeAtomic(c, staged, m.body, 0o644, null);
    const from, const to = .{ try c.abs(staged), try c.abs(rel) };
    _ = try c.must(&.{ "runuser", "-u", admin.name, "--", "cp", "-n", "--", from, to });
}

const testing = std.testing;

test "profile: micro on the server, Lite XL on the desktop, pip only in a venv" {
    const fake = @import("../fake.zig");
    var t = try fake.Root.init();
    defer t.deinit();
    const server = profile(&t.ctx).body;
    try testing.expect(std.mem.indexOf(u8, server, "export EDITOR=micro\n") != null);
    t.ctx.edition = .desktop;
    const desktop = profile(&t.ctx).body;
    try testing.expect(std.mem.indexOf(u8, desktop, "export EDITOR=lite-xl\n") != null);
    for ([_][]const u8{ server, desktop }) |b| {
        try testing.expect(std.mem.indexOf(u8, b, "export PIP_REQUIRE_VIRTUALENV=true\n") != null);
        // ED-04, D10.12: the system's directories at the end of PATH, once.
        const has = "*:/usr/sbin:*) ;; *) PATH=\"$PATH:/usr/sbin:/sbin\" ;; esac\n";
        try testing.expect(std.mem.indexOf(u8, b, has) != null);
        try testing.expect(std.mem.indexOf(u8, b, "export PATH\n") != null);
    }
}

test "nano: line numbers and mouse, soft wrap off (ED-01)" {
    const b = skel[0].body;
    for ([_][]const u8{ "set linenumbers\n", "set mouse\n", "unset softwrap\n" }) |line|
        try testing.expect(std.mem.indexOf(u8, b, line) != null);
}

test "micro: the scheme named in the settings exists and uses terminal colours only (ED-02)" {
    try testing.expect(std.mem.indexOf(u8, skel[1].body, "\"colorscheme\": \"zethro\"") != null);
    try testing.expect(std.mem.endsWith(u8, skel[2].path, "/zethro.micro"));
    const names = [_][]const u8{
        "default", "black", "red", "green", "yellow", "blue", "magenta", "cyan", "white",
    };
    var lines = std.mem.splitScalar(u8, skel[2].body, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        try testing.expect(std.mem.startsWith(u8, line, "color-link "));
        const open = std.mem.indexOfScalar(u8, line, '"').?;
        var words = std.mem.tokenizeAny(u8, line[open + 1 .. line.len - 1], " ,");
        while (words.next()) |w| {
            const colour = if (std.mem.startsWith(u8, w, "bright")) w["bright".len..] else w;
            var known = false;
            for (names ++ [_][]const u8{ "bold", "underline", "italic" }) |n|
                known = known or std.mem.eql(u8, colour, n);
            try testing.expect(known);
        }
    }
}

test "mc skin: every colour is a terminal colour, frames in ASCII (DV-05)" {
    const names = [_][]const u8{
        "",        "default",       "black", "gray",       "red",       "brightred",
        "green",   "brightgreen",   "brown", "yellow",     "blue",      "brightblue",
        "magenta", "brightmagenta", "cyan",  "brightcyan", "lightgray", "white",
    };
    var lines = std.mem.splitScalar(u8, system[1].body, '\n');
    var section: []const u8 = "";
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " ");
        if (line.len == 0 or line[0] == '#') continue;
        if (line[0] == '[') {
            section = line;
            continue;
        }
        if (std.mem.eql(u8, section, "[skin]") or std.mem.startsWith(u8, section, "[widget-") or
            std.mem.eql(u8, section, "[Lines]")) continue;
        const eq = std.mem.indexOfScalar(u8, line, '=').?;
        var pair = std.mem.splitScalar(u8, std.mem.trim(u8, line[eq + 1 ..], " "), ';');
        while (pair.next()) |colour| {
            var known = false;
            for (names) |n| known = known or std.mem.eql(u8, colour, n);
            try testing.expect(known);
        }
    }
}

test "git: the three settings of DV-04" {
    const b = system[0].body;
    for ([_][]const u8{ "defaultBranch = main", "rebase = true", "ui = auto" }) |s|
        try testing.expect(std.mem.indexOf(u8, b, s) != null);
}
