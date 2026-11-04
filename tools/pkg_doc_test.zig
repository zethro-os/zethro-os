// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `pkg_doc.zig` (05-shell-tools DV-06, 08-pipeline RP-09): the documents of
//! `zethro-doc` and the copyright file of every Zethro package.

const std = @import("std");
const doc = @import("pkg_doc.zig");
const pkg = @import("pkg.zig");

const testing = std.testing;
const has = struct {
    fn f(hay: []const u8, needle: []const u8) bool {
        return std.mem.indexOf(u8, hay, needle) != null;
    }
}.f;

fn copyright(theme: bool) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    errdefer out.deinit();
    try doc.copyright(&out.writer, theme);
    return out.toOwnedSlice();
}

test "copyright: the machine-readable format, Apache-2.0 for every file (RP-09)" {
    const text = try copyright(false);
    defer testing.allocator.free(text);
    const head = "Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/\n" ++
        "Upstream-Name: Zethro OS\nUpstream-Contact: George Vasilache <george@zethro.pro>\n\n";
    try testing.expect(std.mem.startsWith(u8, text, head));
    const all = "Files: *\nCopyright: 2026 George Vasilache <george@zethro.pro>\n" ++
        "License: Apache-2.0\n";
    try testing.expect(has(text, all));
    try testing.expect(has(text, "\nLicense: Apache-2.0\n"));
    try testing.expect(has(text, "/usr/share/common-licenses/Apache-2.0"));
    try testing.expect(!has(text, "CC-BY-SA"));
}

test "copyright: the theme adds the terms of theme/LICENSES (RP-09)" {
    const text = try copyright(true);
    defer testing.allocator.free(text);
    try testing.expect(has(text, "Files: *\n"));
    try testing.expect(has(text, "Files: theme/wallpaper/* theme/icons/*\n"));
    try testing.expect(has(text, "License: CC-BY-SA-4.0\n"));
    try testing.expect(has(text, "/usr/share/common-licenses/CC-BY-SA-4.0"));
    try testing.expect(has(text, "Files: theme/mark/*\n"));
    try testing.expect(has(text, "All rights reserved"));
    try testing.expect(has(text, "docs/TRADEMARK.md"));
}

test "copyright: paragraphs apart by one blank line, continuations indented, ASCII" {
    for ([_]bool{ false, true }) |theme| {
        const text = try copyright(theme);
        defer testing.allocator.free(text);
        try testing.expect(std.mem.endsWith(u8, text, "\n") and !has(text, "\n\n\n"));
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |l| {
            for (l) |c| try testing.expect(c >= 0x20 and c < 0x7f);
            if (l.len == 0 or l[0] == ' ') continue;
            // A field line: `Name: value`.
            try testing.expect(std.mem.indexOf(u8, l, ": ") != null);
        }
    }
}

test "docFile: a Markdown document by a plain name (DV-06, SC-02)" {
    for ([_][]const u8{ "01-overview.md", "admin.md", "09-testing.md" }) |n|
        try testing.expect(doc.docFile(n));
    for ([_][]const u8{ "README", ".hidden.md", "a/b.md", "x.MD", "", ".md", "a b.md" }) |n|
        try testing.expect(!doc.docFile(n));
}

test "the documents: the specification and the guides under /usr/share/doc/zethro (DV-06)" {
    try testing.expectEqual(@as(usize, 2), doc.doc_dirs.len);
    try testing.expectEqualStrings("docs/spec", doc.doc_dirs[0][0]);
    try testing.expectEqualStrings("usr/share/doc/zethro/spec", doc.doc_dirs[0][1]);
    try testing.expectEqualStrings("docs/guides", doc.doc_dirs[1][0]);
    try testing.expectEqualStrings("usr/share/doc/zethro/guides", doc.doc_dirs[1][1]);
}

test "copyDocs: every Markdown file of the two directories, nothing else, 0644" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "src/docs/spec");
    try tmp.dir.createDirPath(io, "src/docs/guides/sub");
    try tmp.dir.createDirPath(io, "out");
    const files = [_][]const u8{
        "src/docs/spec/01-overview.md", "src/docs/spec/README",
        "src/docs/guides/user.md",      "src/docs/guides/sub/x.md",
    };
    for (files) |f| try tmp.dir.writeFile(io, .{ .sub_path = f, .data = "# x\n" });
    var src = try tmp.dir.openDir(io, "src", .{});
    defer src.close(io);
    var out = try tmp.dir.openDir(io, "out", .{});
    defer out.close(io);
    try testing.expectEqual(@as(usize, 2), try doc.copyDocs(testing.allocator, io, src, out));
    const st = try out.statFile(io, "usr/share/doc/zethro/spec/01-overview.md", .{});
    try testing.expectEqual(@as(std.posix.mode_t, 0o644), st.permissions.toMode() & 0o777);
    _ = try out.statFile(io, "usr/share/doc/zethro/guides/user.md", .{});
    try testing.expectError(
        error.FileNotFound,
        out.statFile(io, "usr/share/doc/zethro/spec/README", .{}),
    );
    try testing.expectError(
        error.FileNotFound,
        out.statFile(io, "usr/share/doc/zethro/guides/sub/x.md", .{}),
    );
}

test "zethro-doc: no binary, no tree, architecture all, section doc (DV-06)" {
    const args = [_][]const u8{
        "--name", "zethro-doc", "--root", ".", "--version", "1.0.1", "--out", "zig-out/pkg",
    };
    const o = try pkg.parseArgs(&args);
    try testing.expect(o.exe == null and o.tree == null);
    const with_exe = args ++ [_][]const u8{ "--exe", "zig-out/bin/x" };
    try testing.expectError(error.BadValue, pkg.parseArgs(&with_exe));
    const s = pkg.spec(.@"zethro-doc");
    try testing.expectEqualStrings("all", s.arch);
    try testing.expectEqualStrings("doc", s.section);
    try testing.expect(s.docs);
    try testing.expect(!pkg.spec(.@"zethro-examples").docs);
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const name = try pkg.debName(a.allocator(), .@"zethro-doc", "1.0.1");
    try testing.expectEqualStrings("zethro-doc_1.0.1_all.deb", name);
}

test "the theme's copyright alone carries the artwork's terms (RP-09)" {
    try testing.expect(doc.themeTerms(.@"zethro-theme"));
    for ([_]pkg.Package{ .@"zethro-setup", .@"zethro-doc", .@"zethro-keyring" }) |p|
        try testing.expect(!doc.themeTerms(p));
}
