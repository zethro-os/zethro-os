// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The texts the system names itself with (03-installer IN-16, ST-18): `/etc/os-release`,
//! `/etc/issue`, the login message, and Zethro's `/etc/adduser.conf` from Debian's. Written
//! by the image builder for stage 1 and by stage 2.
//!
//! Invariants: the version passes `pkglist.validVersion` before it is written; the codename
//! stays Debian's, so apt and unattended-upgrades keep matching Debian's origins.

const std = @import("std");
const Io = std.Io;

pub const home_url = "https://zethro.pro/";
pub const bug_url = "https://github.com/zethro-os/zethro-os/issues";
pub const dshell = "DSHELL=/usr/bin/zsh";

/// IN-16: `/etc/os-release`.
pub fn osRelease(w: *Io.Writer, version: []const u8) Io.Writer.Error!void {
    try w.print(
        \\NAME="Zethro OS"
        \\PRETTY_NAME="Zethro OS {0s} (built on Debian 13)"
        \\ID=zethro
        \\ID_LIKE=debian
        \\VERSION="{0s} (trixie)"
        \\VERSION_ID="{0s}"
        \\VERSION_CODENAME=trixie
        \\HOME_URL="{1s}"
        \\BUG_REPORT_URL="{2s}"
        \\
    , .{ version, home_url, bug_url });
}

/// ST-18: `/etc/issue`, agetty's escapes for the host name and the terminal.
pub fn issue(w: *Io.Writer, version: []const u8) Io.Writer.Error!void {
    try w.print("Zethro OS {s} (built on Debian 13) \\n \\l\n\n", .{version});
}

/// ST-18: `/etc/motd.d/zethro`.
pub fn motd(w: *Io.Writer, version: []const u8) Io.Writer.Error!void {
    try w.print("Zethro OS {s} (built on Debian 13)\n", .{version});
}

/// ST-18: Debian's `adduser.conf` with `DSHELL` set to zsh: in place of its commented
/// default, or at the end.
pub fn adduserConf(arena: std.mem.Allocator, debian: []const u8) ![]const u8 {
    var out: Io.Writer.Allocating = .init(arena);
    var set = false;
    var lines = std.mem.splitScalar(u8, debian, '\n');
    while (lines.next()) |line| {
        if (lines.peek() == null and line.len == 0) break;
        const t = std.mem.trim(u8, line, " \t");
        const shell_line = std.mem.startsWith(u8, t, "#DSHELL=") or
            std.mem.startsWith(u8, t, "DSHELL=");
        if (!set and shell_line) {
            try out.writer.print("{s}\n", .{dshell});
            set = true;
        } else try out.writer.print("{s}\n", .{line});
    }
    if (!set) try out.writer.print("{s}\n", .{dshell});
    return out.written();
}

test {
    _ = @import("identity_test.zig");
}
