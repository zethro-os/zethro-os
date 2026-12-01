// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `archive.zig` (08-pipeline RP-02; R-PIPE-04, R-SEC-08), kept apart so each
//! file stays within STANDARD CS-04.

const std = @import("std");
const archive = @import("archive.zig");
const Report = @import("../report.zig").Report;
const fake = @import("../../setup/fake.zig");

const testing = std.testing;

fn report(t: *fake.Root) Report {
    return .{ .arena = t.ctx.arena };
}

const zethro_sources =
    \\# 08-pipeline RP-02, RP-04: the zethro repository, verified with its key (R-SEC-08).
    \\Types: deb
    \\URIs: http://10.0.2.100/
    \\Suites: zethro
    \\Components: main
    \\Signed-By: /usr/share/keyrings/zethro-archive-keyring.pgp
    \\
;

const debian_sources =
    \\Types: deb
    \\URIs: https://deb.debian.org/debian
    \\Suites: trixie trixie-updates
    \\Components: main
    \\Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
    \\
    \\Types: deb
    \\URIs: https://security.debian.org/debian-security
    \\Suites: trixie-security
    \\Components: main
    \\Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
    \\
;

/// An installed system as stage 1 leaves it: the keyring package, its key and source.
fn installed(t: *fake.Root) !void {
    try t.write("usr/share/keyrings/zethro-archive-keyring.pgp", "\x98\x33key");
    try t.write("etc/apt/sources.list.d/zethro.sources", zethro_sources);
    try t.write("etc/apt/sources.list.d/debian.sources", debian_sources);
    const q = "dpkg-query -W -f ${Status} ${Version} zethro-keyring";
    try t.fake.answer(q, "install ok installed 0.7.0");
}

test "keyring: the package installed, its key and the zethro source (R-PIPE-04)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installed(t);
    var r = report(t);
    try archive.keyring(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    const want = "zethro-keyring 0.7.0: the zethro source and its key";
    try testing.expectEqualStrings(want, r.lines.items[0].text);
    try t.ctx.root.deleteFile(t.ctx.io, "usr/share/keyrings/zethro-archive-keyring.pgp");
    var f = report(t);
    try archive.keyring(&t.ctx, &f);
    try testing.expectEqual(@as(usize, 1), f.count(.fail));
}

test "keyring: a source without its key, or the package missing, fails" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installed(t);
    const unsigned = try std.mem.replaceOwned(u8, t.ctx.arena, zethro_sources, "Signed-By", "X-By");
    try t.write("etc/apt/sources.list.d/zethro.sources", unsigned);
    var r = report(t);
    try archive.keyring(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 1), r.count(.fail));
    try installed(t);
    const q = "dpkg-query -W -f ${Status} ${Version} zethro-keyring";
    try t.fake.on(q, .{ .ok = false, .stdout = "", .stderr = "no packages found" });
    var m = report(t);
    try archive.keyring(&t.ctx, &m);
    try testing.expectEqual(@as(usize, 1), m.count(.fail));
}

test "signed: every source names its key, none is trusted without one (R-SEC-08)" {
    var t = try fake.Root.init();
    defer t.deinit();
    try installed(t);
    var r = report(t);
    try archive.signed(&t.ctx, &r);
    try testing.expectEqual(@as(usize, 0), r.count(.fail));
    try testing.expectEqualStrings("3 sources, each signed by its key", r.lines.items[0].text);
    // A stanza without Signed-By, a trusted option, a one-line list with [trusted=yes]: each fails.
    const second = std.mem.lastIndexOf(u8, debian_sources, "Signed-By").?;
    try t.write("etc/apt/sources.list.d/debian.sources", debian_sources[0..second]);
    var a = report(t);
    try archive.signed(&t.ctx, &a);
    try testing.expectEqual(@as(usize, 1), a.count(.fail));
    try installed(t);
    try t.write("etc/apt/sources.list.d/x.sources", "Types: deb\nURIs: http://x/\nSuites: s\n" ++
        "Components: main\nSigned-By: /k.pgp\nTrusted: yes\n");
    var b = report(t);
    try archive.signed(&t.ctx, &b);
    try testing.expectEqual(@as(usize, 1), b.count(.fail));
    try t.ctx.root.deleteFile(t.ctx.io, "etc/apt/sources.list.d/x.sources");
    try t.write("etc/apt/sources.list", "deb [trusted=yes] http://x/ s main\n");
    var c = report(t);
    try archive.signed(&t.ctx, &c);
    try testing.expectEqual(@as(usize, 1), c.count(.fail));
}
