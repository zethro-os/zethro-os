// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The security options of R-SEC-10 a system chose (03-installer IN-14, ST-16; 07-security
//! HD-04): `/etc/zethro/options`, one name a line, written by an install with a preseeded
//! answer or by an administrator; and the packages of `options.list` they need (02-base PK-06).
//!
//! Invariants: a name is one of the enum's, each at most once, `strict` on the server alone;
//! anything else is `error.BadOptions`, so nothing of the file reaches a command (SC-02).

const std = @import("std");
const step = @import("step.zig");
const pkglist = @import("../pkglist.zig");

pub const Option = enum { usbguard, auditd, strict };
pub const Set = std.EnumSet(Option);

pub const path = "etc/zethro/options";

pub const Error = error{BadOptions};

/// The options of `text` on `edition`; comments and blank lines aside.
pub fn parse(text: []const u8, edition: step.Edition) Error!Set {
    var set: Set = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        const o = std.meta.stringToEnum(Option, line) orelse return error.BadOptions;
        if (set.contains(o)) return error.BadOptions;
        if (o == .strict and edition != .server) return error.BadOptions;
        set.insert(o);
    }
    return set;
}

/// The options of the system; no file is none.
pub fn read(c: *step.Ctx) !Set {
    return parse(try c.read(path) orelse "", c.edition);
}

/// The packages of `options.list` that `set` needs, in list order: each is named as its option.
pub fn packages(arena: std.mem.Allocator, set: Set) ![]const []const u8 {
    var line_no: usize = 0;
    const list = try pkglist.parse(arena, @embedFile("list_options"), &line_no);
    var out: std.ArrayList([]const u8) = .empty;
    for (list.entries) |e| {
        const o = std.meta.stringToEnum(Option, e.name) orelse return error.BadOptions;
        if (set.contains(o)) try out.append(arena, e.name);
    }
    return out.items;
}

test {
    _ = @import("choices_test.zig");
}
