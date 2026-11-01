// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `epoch.zig` (08-pipeline PB-01), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const epoch = @import("epoch.zig");

const testing = std.testing;

test "valid: the decimal seconds, at most ten digits, or none" {
    try testing.expectEqualStrings("1792800000", epoch.valid("1792800000").?);
    for ([_][]const u8{ "", "-1", "17928 00000", "=1", "0x10", "12345678901" }) |bad|
        try testing.expect(epoch.valid(bad) == null);
}

test "choose: the commit date first, SOURCE_DATE_EPOCH without git, none without either" {
    // git's answer ends in a newline.
    try testing.expectEqualStrings("1792800000", epoch.choose("1792800000\n", "17").?);
    // Without git, or outside a repository (no answer), the environment stands for it.
    try testing.expectEqualStrings("1761696000", epoch.choose(null, "1761696000").?);
    // An answer that is not a date is no answer; nor is a bad environment value.
    const fatal = "fatal: not a git repository\n";
    try testing.expectEqualStrings("1761696000", epoch.choose(fatal, "1761696000").?);
    try testing.expect(epoch.choose(null, "yesterday") == null);
    try testing.expect(epoch.choose(null, null) == null);
}

test "commitDate: no git on the path, or not a repository, is no date, not an error" {
    // A directory that is no repository (a temporary one would sit inside this repository's
    // cache): git answers with an error, the date is none.
    try testing.expect(epoch.commitDateIn(testing.allocator, testing.io, "git", "/") == null);
    // A program that is not there, as git in the Actions container.
    const absent = "zethro-no-such-git";
    try testing.expect(epoch.commitDateIn(testing.allocator, testing.io, absent, ".") == null);
}
