// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `point.zig` (08-pipeline RL-01 to RL-03), kept apart so each file stays
//! within STANDARD CS-04.

const std = @import("std");
const point = @import("point.zig");

const testing = std.testing;

const sums_text =
    "d33ed0c64bde5ff43445c0c530f9da599954d8585771c55345cb840d7997d4a7  " ++
    "debian-edu-13.8.0-amd64-netinst.iso\n" ++
    "a7ef94ac2fb9a7fec454552abd629b7cc9d5155c886165a45649f5ce6167e355  " ++
    "debian-13.8.0-amd64-netinst.iso\n" ++
    "d6d4e0d038936230229a66b7c1765452e73c72a962e79dbb99544882295271e8  " ++
    "debian-mac-13.8.0-amd64-netinst.iso\n";

test "netinst: the one netinst of SHA256SUMS, its release and digest (RL-01)" {
    const n = point.netinst(sums_text) orelse return error.Missing;
    try testing.expectEqualStrings("debian-13.8.0-amd64-netinst.iso", n.name);
    try testing.expectEqual(point.Release{ .major = 13, .minor = 8, .patch = 0 }, n.release);
    try testing.expectEqualStrings(
        "a7ef94ac2fb9a7fec454552abd629b7cc9d5155c886165a45649f5ce6167e355",
        n.sha256,
    );
    try testing.expect(point.netinst("") == null);
    // Two netinst lines are none: the sums must name exactly one.
    const two = sums_text ++ "a7ef94ac2fb9a7fec454552abd629b7cc9d5155c886165a45649f5ce6167e355" ++
        "  debian-13.9.0-amd64-netinst.iso\n";
    try testing.expect(point.netinst(two) == null);
}

test "parseName: only debian-M.m.p-amd64-netinst.iso of plain numbers" {
    try testing.expectEqual(
        point.Release{ .major = 13, .minor = 10, .patch = 1 },
        point.parseName("debian-13.10.1-amd64-netinst.iso").?,
    );
    const bad = [_][]const u8{
        "debian-13.7-amd64-netinst.iso",       "debian-13.7.0-arm64-netinst.iso",
        "debian-13.x.0-amd64-netinst.iso",     "debian-13.7.0.1-amd64-netinst.iso",
        "debian-edu-13.7.0-amd64-netinst.iso", "debian-13..0-amd64-netinst.iso",
        "debian-1300.7.0-amd64-netinst.iso",
    };
    for (bad) |b| try testing.expect(point.parseName(b) == null);
}

test "compare: newer, current, older and another major (RL-01)" {
    const R = point.Release;
    const pin: R = .{ .major = 13, .minor = 7, .patch = 0 };
    const cases = [_]struct { R, point.Verdict }{
        .{ .{ .major = 13, .minor = 8, .patch = 0 }, .newer },
        .{ .{ .major = 13, .minor = 7, .patch = 1 }, .newer },
        .{ pin, .current },
        .{ .{ .major = 13, .minor = 6, .patch = 9 }, .older },
        .{ .{ .major = 14, .minor = 0, .patch = 0 }, .other_major },
    };
    for (cases) |c| try testing.expectEqual(c[1], point.compare(pin, c[0]));
}

test "imageUrl: the release's own directory on cdimage" {
    var buf: [128]u8 = undefined;
    try testing.expectEqualStrings(
        "https://cdimage.debian.org/debian-cd/13.8.0/amd64/iso-cd",
        try point.imageUrl(&buf, .{ .major = 13, .minor = 8, .patch = 0 }),
    );
}

test "indexDate: the Date of InRelease, its day and the snapshot after it (RL-03)" {
    const in_release = "Origin: Debian\nVersion: 13.8\nDate: Sat, 31 Oct 2026 09:12:01 UTC\n";
    const d = try point.indexDate(in_release);
    try testing.expectEqualStrings("2026-10-31", &d.day);
    try testing.expectEqualStrings("20261101T000000Z", &d.snapshot);
    const dec = try point.indexDate("Date: Thu, 31 Dec 2026 23:00:00 UTC\n");
    try testing.expectEqualStrings("20270101T000000Z", &dec.snapshot);
    try testing.expectError(error.BadIndex, point.indexDate("Version: 13.8\n"));
    try testing.expectError(error.BadIndex, point.indexDate("Date: 31 Oct 2026\n"));
}

test "indexVersion: InRelease must name the point release (RL-02)" {
    const r: point.Release = .{ .major = 13, .minor = 8, .patch = 0 };
    try testing.expect(point.indexVersion("Suite: stable\nVersion: 13.8\n", r));
    try testing.expect(!point.indexVersion("Version: 13.7\n", r));
    try testing.expect(!point.indexVersion("Version: 13.80\n", r));
}

test "bumpPatch: the version's patch raised by one, nothing else of the manifest (RL-03)" {
    const zon = ".{\n    .name = .zethro_os,\n    .version = \"0.9.0\",\n    .x = \"0.9.0\",\n}\n";
    const out = try point.bumpPatch(testing.allocator, zon);
    defer testing.allocator.free(out);
    try testing.expectEqualStrings(
        ".{\n    .name = .zethro_os,\n    .version = \"0.9.1\",\n    .x = \"0.9.0\",\n}\n",
        out,
    );
    const nine = try point.bumpPatch(testing.allocator, "    .version = \"1.2.9\",\n");
    defer testing.allocator.free(nine);
    try testing.expectEqualStrings("    .version = \"1.2.10\",\n", nine);
    try testing.expectError(error.BadManifest, point.bumpPatch(testing.allocator, ".{}\n"));
}

test "installs: the Inst lines of apt-get -s, name and version" {
    const out =
        \\NOTE: This is only a simulation!
        \\Inst libc6 (2.41-12 Debian:13.8/stable [amd64])
        \\Inst bpftool (7.5.0+6.12.110-1 Debian:13.8/stable [amd64])
        \\Conf libc6 (2.41-12 Debian:13.8/stable [amd64])
        \\Inst tzdata (2026a-0+deb13u1 Debian:13.8/stable, Debian:13.8/stable [all])
        \\
    ;
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const got = try point.installs(a.allocator(), out);
    try testing.expectEqual(@as(usize, 3), got.len);
    try testing.expectEqualStrings("libc6", got[0].name);
    try testing.expectEqualStrings("2.41-12", got[0].version);
    try testing.expectEqualStrings("tzdata", got[2].name);
    try testing.expectEqualStrings("2026a-0+deb13u1", got[2].version);
    try testing.expectError(error.BadResolve, point.installs(a.allocator(), "Inst ../x (1 a)\n"));
}

test "packagesOf: name and version of each stanza of a Packages file" {
    const text = "Package: aa\nVersion: 1\nFilename: pool/main/a/aa/aa_1_all.deb\n\n" ++
        "Package: bb\nSource: xx\nVersion: 2:3\n";
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const got = try point.packagesOf(a.allocator(), text);
    try testing.expectEqual(@as(usize, 2), got.len);
    try testing.expectEqualStrings("bb", got[1].name);
    try testing.expectEqualStrings("2:3", got[1].version);
}

const index_text =
    \\Package: zz
    \\Version: 1.0-1
    \\Filename: pool/main/z/zz/zz_1.0-1_amd64.deb
    \\Size: 10
    \\SHA256: 1111111111111111111111111111111111111111111111111111111111111111
    \\
    \\Package: aa
    \\Version: 2.0-1
    \\Filename: pool/main/a/aa/aa_2.0-1_all.deb
    \\Size: 20
    \\SHA256: 2222222222222222222222222222222222222222222222222222222222222222
    \\
    \\Package: base
    \\Version: 3
    \\Filename: pool/main/b/base/base_3_amd64.deb
    \\Size: 30
    \\SHA256: 3333333333333333333333333333333333333333333333333333333333333333
    \\
    \\Package: dd
    \\Version: 4
    \\Filename: pool/main/d/dd/dd_4_amd64.deb
    \\Size: 40
    \\SHA256: 4444444444444444444444444444444444444444444444444444444444444444
    \\
;

test "lock: the union less the netinst, sorted, Edition on one edition's entries (RL-02)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const P = point.Pkg;
    const server = [_]P{
        .{ .name = "zz", .version = "1.0-1" }, .{ .name = "base", .version = "3" },
    };
    const desktop = [_]P{
        .{ .name = "aa", .version = "2.0-1" }, .{ .name = "zz", .version = "1.0-1" },
        .{ .name = "base", .version = "3" },   .{ .name = "dd", .version = "4" },
    };
    const netinst = [_]P{.{ .name = "base", .version = "3" }};
    var w: std.Io.Writer.Allocating = .init(a.allocator());
    try point.lock(a.allocator(), &w.writer, "# head\n", index_text, &server, &desktop, &netinst);
    try testing.expectEqualStrings(
        \\# head
        \\
        \\Package: aa
        \\Version: 2.0-1
        \\Filename: pool/main/a/aa/aa_2.0-1_all.deb
        \\Size: 20
        \\SHA256: 2222222222222222222222222222222222222222222222222222222222222222
        \\Edition: desktop
        \\
        \\Package: dd
        \\Version: 4
        \\Filename: pool/main/d/dd/dd_4_amd64.deb
        \\Size: 40
        \\SHA256: 4444444444444444444444444444444444444444444444444444444444444444
        \\Edition: desktop
        \\
        \\Package: zz
        \\Version: 1.0-1
        \\Filename: pool/main/z/zz/zz_1.0-1_amd64.deb
        \\Size: 10
        \\SHA256: 1111111111111111111111111111111111111111111111111111111111111111
        \\
    , w.written());
    // A resolved package the index lacks stops the run.
    const lost = [_]P{.{ .name = "zz", .version = "9" }};
    try testing.expectError(
        error.NotInIndex,
        point.lock(a.allocator(), &w.writer, "", index_text, &lost, &lost, &netinst),
    );
}

test "the lock written by lock parses as a pool lock" {
    const poollock = @import("poollock.zig");
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const one = [_]point.Pkg{.{ .name = "zz", .version = "1.0-1" }};
    var w: std.Io.Writer.Allocating = .init(a.allocator());
    try point.lock(a.allocator(), &w.writer, "# head\n", index_text, &one, &one, &.{});
    var line_no: usize = 0;
    const l = try poollock.parse(testing.allocator, w.written(), &line_no);
    defer l.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 1), l.entries.len);
}

test "baseText: conf/base.zon from its template, which tools/base.zig accepts (RL-03)" {
    const base = @import("base.zig");
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const committed = @embedFile("conf_base");
    const now = try base.parse(testing.allocator, a.allocator(), committed);
    var w: std.Io.Writer.Allocating = .init(a.allocator());
    try point.baseText(&w.writer, now, .{
        .release = .{ .major = 13, .minor = 8, .patch = 0 },
        .sha256 = "a7ef94ac2fb9a7fec454552abd629b7cc9d5155c886165a45649f5ce6167e355",
        .day = "2026-10-31".*,
        .snapshot = "20261101T000000Z".*,
    });
    const text = try a.allocator().dupeSentinel(u8, w.written(), 0);
    const next = try base.parse(testing.allocator, a.allocator(), text);
    try testing.expectEqualStrings("13.8", next.release);
    try testing.expectEqualStrings("20261101T000000Z", next.snapshot);
    try testing.expectEqualStrings("debian-13.8.0-amd64-netinst.iso", next.image.name);
    try testing.expectEqualStrings(
        "https://cdimage.debian.org/debian-cd/13.8.0/amd64/iso-cd",
        next.image.url,
    );
    try testing.expectEqualStrings(now.mirror, next.mirror);
    try testing.expect(std.mem.indexOf(u8, w.written(), "13.8 released 2026-10-31") != null);
}

test "the committed conf/base.zon is the template's own output" {
    const base = @import("base.zig");
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const committed = @embedFile("conf_base");
    const now = try base.parse(testing.allocator, a.allocator(), committed);
    const r = point.parseName(now.image.name) orelse return error.BadPin;
    const day = point.dayOf(committed) orelse return error.BadPin;
    var w: std.Io.Writer.Allocating = .init(a.allocator());
    try point.baseText(&w.writer, now, .{
        .release = r,
        .sha256 = now.image.sha256,
        .day = day,
        .snapshot = now.snapshot[0..16].*,
    });
    try testing.expectEqualStrings(committed, w.written());
}

test "branch and commit message of the point release (RL-03)" {
    var buf: [64]u8 = undefined;
    try testing.expectEqualStrings(
        "dev/point-13.8",
        try point.branch(&buf, .{ .major = 13, .minor = 8, .patch = 0 }),
    );
    var mbuf: [256]u8 = undefined;
    const m = try point.message(&mbuf, .{ .major = 13, .minor = 8, .patch = 1 });
    try testing.expect(std.mem.startsWith(u8, m, "point-release: Debian 13.8.1\n"));
    try testing.expect(std.mem.endsWith(u8, m, "\n\nAuthored-By: Geo & team\n"));
}

test "the committed pool.lock's header is lockHeader's own output (RL-03)" {
    const base = @import("base.zig");
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const committed = @embedFile("conf_base");
    const now = try base.parse(testing.allocator, a.allocator(), committed);
    const lock_text = @embedFile("pool_lock");
    const end = std.mem.indexOf(u8, lock_text, "\nPackage: ") orelse return error.NoEntry;
    var w: std.Io.Writer.Allocating = .init(a.allocator());
    const day = point.dayOf(committed) orelse return error.BadPin;
    try point.lockHeader(&w.writer, now, &day);
    try testing.expectEqualStrings(lock_text[0..end], w.written());
}

test "listFiles: an edition's lists with the included server.list, the firmware's, the options" {
    const d = point.listFiles(.desktop, .bios);
    const want_d = [_][]const u8{ "server.list", "desktop.list", "bios.list", "options.list" };
    try testing.expectEqual(want_d.len, d.len);
    for (want_d, d) |w, g| try testing.expectEqualStrings(w, g);
    const s = point.listFiles(.server, .uefi);
    const want_s = [_][]const u8{ "server.list", "server-only.list", "uefi.list", "options.list" };
    try testing.expectEqual(want_s.len, s.len);
    for (want_s, s) |w, g| try testing.expectEqualStrings(w, g);
}

test "listUrl: the address of an index file apt stored, for the fetch log (PB-05)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const m = "https://deb.debian.org/debian";
    try testing.expectEqualStrings(
        "https://deb.debian.org/debian/dists/trixie/main/binary-amd64/Packages",
        (try point.listUrl(
            a.allocator(),
            m,
            "deb.debian.org_debian_dists_trixie_main_binary-amd64_Packages",
        )).?,
    );
    try testing.expectEqualStrings(
        "https://deb.debian.org/debian/dists/trixie/InRelease",
        (try point.listUrl(a.allocator(), m, "deb.debian.org_debian_dists_trixie_InRelease")).?,
    );
    try testing.expect(try point.listUrl(a.allocator(), m, "other.example_debian_dists_x") == null);
}
