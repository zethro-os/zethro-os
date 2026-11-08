// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `identity.zig` (03-installer IN-16, ST-18): the texts the system names
//! itself with, and Zethro's `adduser.conf` from Debian's.

const std = @import("std");
const identity = @import("identity.zig");

const testing = std.testing;

test "osRelease: Zethro OS, like Debian, codename trixie (IN-16)" {
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    try identity.osRelease(&w.writer, "1.0.1");
    try testing.expectEqualStrings(
        \\NAME="Zethro OS"
        \\PRETTY_NAME="Zethro OS 1.0.1 (built on Debian 13)"
        \\ID=zethro
        \\ID_LIKE=debian
        \\VERSION="1.0.1 (trixie)"
        \\VERSION_ID="1.0.1"
        \\VERSION_CODENAME=trixie
        \\HOME_URL="https://zethro.pro/"
        \\BUG_REPORT_URL="https://github.com/zethro-os/zethro-os/issues"
        \\
    , w.written());
}

test "issue and motd: the release on the console and at login (ST-18)" {
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    try identity.issue(&w.writer, "1.0.1");
    try testing.expectEqualStrings("Zethro OS 1.0.1 (built on Debian 13) \\n \\l\n\n", w.written());
    var m: std.Io.Writer.Allocating = .init(testing.allocator);
    defer m.deinit();
    try identity.motd(&m.writer, "1.0.1");
    try testing.expectEqualStrings("Zethro OS 1.0.1 (built on Debian 13)\n", m.written());
}

test "adduserConf: Debian's text with DSHELL set to zsh (ST-18)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const debian = "# The login shell.\n# Default: DSHELL=/bin/bash\n#DSHELL=/bin/bash\n" ++
        "DHOME=/home\n";
    try testing.expectEqualStrings(
        "# The login shell.\n# Default: DSHELL=/bin/bash\nDSHELL=/usr/bin/zsh\nDHOME=/home\n",
        try identity.adduserConf(a.allocator(), debian),
    );
    // A text without the commented line gets the setting at its end.
    try testing.expectEqualStrings(
        "DHOME=/home\nDSHELL=/usr/bin/zsh\n",
        try identity.adduserConf(a.allocator(), "DHOME=/home\n"),
    );
}
