// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The `zethro-keyring` package's two files (08-pipeline RP-02, RP-04): the repository's
//! public key and the `zethro` source naming it, at the address of `conf/repo.zon`; the
//! address the test images name instead (09-testing MX-09).
//!
//! Invariants: an address enters the source only after `validUrl` accepted it (SC-01), so the
//! source is one stanza whatever the address holds.

const std = @import("std");
const Io = std.Io;

pub const key_path = "usr/share/keyrings/zethro-archive-keyring.pgp";
pub const sources_path = "etc/apt/sources.list.d/zethro.sources";
/// 09-testing MX-09: the runner's file server on the guest's network.
pub const test_url = "http://10.0.2.100/";

/// `http://` or `https://`, a host of letters, digits, dots and hyphens, a path of the same
/// with `/`, `_` and `~`, ending in `/`; no user, query or fragment, and a port only on
/// `http://127.0.0.1`, the rehearsal's address (08-pipeline RL-09).
pub fn validUrl(url: []const u8) bool {
    const rest = if (std.mem.startsWith(u8, url, "https://"))
        url["https://".len..]
    else if (std.mem.startsWith(u8, url, "http://"))
        url["http://".len..]
    else
        return false;
    const slash = std.mem.indexOfScalar(u8, rest, '/') orelse return false;
    if (slash == 0 or rest[rest.len - 1] != '/') return false;
    var host = rest[0..slash];
    const loopback = "127.0.0.1:";
    const plain = std.mem.startsWith(u8, url, "http://");
    if (plain and std.mem.startsWith(u8, host, loopback)) {
        const port = host[loopback.len..];
        if (port.len == 0 or port.len > 5) return false;
        for (port) |c| if (!std.ascii.isDigit(c)) return false;
        host = host[0 .. loopback.len - 1];
    }
    for (host) |c| if (!std.ascii.isAlphanumeric(c) and c != '.' and c != '-')
        return false;
    for (rest[slash..]) |c| if (!std.ascii.isAlphanumeric(c) and
        std.mem.indexOfScalar(u8, "./-_~", c) == null) return false;
    return true;
}

const sources_format =
    \\# 08-pipeline RP-02, RP-04: the zethro repository, verified with its key (R-SEC-08).
    \\Types: deb
    \\URIs: {s}
    \\Suites: zethro
    \\Components: main
    \\Signed-By: /{s}
    \\
;

/// The `zethro` source at `url`, which `validUrl` accepted.
pub fn sources(w: *Io.Writer, url: []const u8) Io.Writer.Error!void {
    try w.print(sources_format, .{ url, key_path });
}

/// The source of the test images (09-testing MX-09).
pub const test_sources = std.fmt.comptimePrint(sources_format, .{ test_url, key_path });

test {
    _ = @import("keyring_test.zig");
}
