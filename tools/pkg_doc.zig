// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The documents of the Zethro packages (05-shell-tools DV-06, 08-pipeline RP-09): the
//! specification and the guides that `zethro-doc` installs in `/usr/share/doc/zethro`, and
//! the copyright file of every package, in Debian's machine-readable format 1.0.
//!
//! Invariants: a document is a plain `.md` name of the two directories, nothing below them
//! and nothing else (SC-02); writes stay below the package tree (SC-11); modes are set.

const std = @import("std");
const Io = std.Io;
const pkg = @import("pkg.zig");

/// DV-06: `{from, to}`, the repository's directory and where the package installs it.
pub const doc_dirs = [_][2][]const u8{
    .{ "docs/spec", "usr/share/doc/zethro/spec" },
    .{ "docs/guides", "usr/share/doc/zethro/guides" },
};

/// DV-06: a document by a plain name, `[a-z0-9-]` and `.md`.
pub fn docFile(name: []const u8) bool {
    if (!std.mem.endsWith(u8, name, ".md")) return false;
    const stem = name[0 .. name.len - 3];
    if (stem.len == 0) return false;
    for (stem) |c| if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and c != '-') return false;
    return true;
}

/// DV-06: every document of `doc_dirs` below `src` to its place below `root`, mode 0644;
/// returns how many.
pub fn copyDocs(gpa: std.mem.Allocator, io: Io, src: Io.Dir, root: Io.Dir) !usize {
    var n: usize = 0;
    for (doc_dirs) |d| {
        var dir = try src.openDir(io, d[0], .{ .iterate = true });
        defer dir.close(io);
        try root.createDirPath(io, d[1]);
        var it = dir.iterate();
        while (try it.next(io)) |e| {
            if (e.kind != .file or !docFile(e.name)) continue;
            const to = try std.fmt.allocPrint(gpa, "{s}/{s}", .{ d[1], e.name });
            defer gpa.free(to);
            try Io.Dir.copyFile(dir, e.name, root, to, io, .{ .permissions = .fromMode(0o644) });
            n += 1;
        }
    }
    return n;
}

/// RP-09: the theme's copyright file carries the artwork's terms of `theme/LICENSES`.
pub fn themeTerms(p: pkg.Package) bool {
    return p == .@"zethro-theme";
}

const owner = "2026 George Vasilache <george@zethro.pro>";

const head =
    \\Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
    \\Upstream-Name: Zethro OS
    \\Upstream-Contact: George Vasilache <george@zethro.pro>
    \\
    \\Files: *
    \\Copyright:
++ " " ++ owner ++ "\n" ++
    \\License: Apache-2.0
    \\
;

/// RP-09, `theme/LICENSES` sec. 1 and 2.
const artwork =
    \\
    \\Files: theme/wallpaper/* theme/icons/*
    \\Copyright:
++ " " ++ owner ++ "\n" ++
    \\License: CC-BY-SA-4.0
    \\Comment: Rendered into /usr/share/backgrounds/zethro/ and /usr/share/icons/Zethro/.
    \\
    \\Files: theme/mark/*
    \\Copyright:
++ " " ++ owner ++ "\n" ++
    \\License: other
    \\ All rights reserved. The Zethro OS mark and wordmark and the Zethro Core mark, and
    \\ every image rendered from them, such as /usr/share/zethro/theme/mark/, may be used
    \\ only to identify Zethro OS. No other use, and no modified mark or wordmark, without
    \\ the written permission of the project owner; the trademark policy is
    \\ docs/TRADEMARK.md of the Zethro OS repository.
    \\
;

const apache =
    \\
    \\License: Apache-2.0
    \\ Licensed under the Apache License, Version 2.0 (the "License"); you may not use
    \\ this file except in compliance with the License. Unless required by applicable law
    \\ or agreed to in writing, software distributed under the License is distributed on
    \\ an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
    \\ implied. See the License for the specific language governing permissions and
    \\ limitations under the License.
    \\ .
    \\ On Debian systems, the complete text of the Apache License, Version 2.0 can be
    \\ found in /usr/share/common-licenses/Apache-2.0.
    \\
;

const cc_by_sa =
    \\
    \\License: CC-BY-SA-4.0
    \\ Creative Commons Attribution-ShareAlike 4.0 International,
    \\ https://creativecommons.org/licenses/by-sa/4.0/legalcode
    \\ .
    \\ On Debian systems, the complete text of the licence can be found in
    \\ /usr/share/common-licenses/CC-BY-SA-4.0.
    \\
;

/// RP-09: the text of `/usr/share/doc/<name>/copyright`.
pub fn copyright(w: *Io.Writer, theme: bool) Io.Writer.Error!void {
    try w.writeAll(head);
    if (theme) try w.writeAll(artwork);
    try w.writeAll(apache);
    if (theme) try w.writeAll(cc_by_sa);
}

/// RP-08, RP-09: `/usr/share/doc/<name>/changelog`, dated with the commit date, and the
/// copyright file beside it.
pub fn writeDocDir(arena: std.mem.Allocator, io: Io, root: Io.Dir, o: pkg.Options) !void {
    const releases = try pkg.parseReleases(arena, @embedFile("conf_releases"));
    const secs = if (o.epoch) |e| std.fmt.parseInt(i64, e, 10) catch 0 else 0;
    var text: Io.Writer.Allocating = .init(arena);
    try pkg.changelog(&text.writer, o.name, o.version, releases, secs);
    const dir = try std.fmt.allocPrint(arena, "usr/share/doc/{t}", .{o.name});
    try root.createDirPath(io, dir);
    const path = try std.fmt.allocPrint(arena, "{s}/changelog", .{dir});
    try pkg.place(io, root, path, text.written(), 0o644);
    var terms: Io.Writer.Allocating = .init(arena);
    try copyright(&terms.writer, themeTerms(o.name));
    const rights = try std.fmt.allocPrint(arena, "{s}/copyright", .{dir});
    try pkg.place(io, root, rights, terms.written(), 0o644);
}

test {
    _ = @import("pkg_doc_test.zig");
}
