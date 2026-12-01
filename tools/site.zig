// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `site` (08-pipeline sec. 5, WS-01 to WS-08): the static website of Zethro OS from the
//! repository: the home and the downloads, the guides of `docs/guides/`, the screenshots of
//! `site/screens/`, the changelog of the tags, the stylesheet of the design sheet; then the
//! check of every page (WS-06).
//!
//! Invariants: reads only below the root and writes only below `out` (SC-11); git by argument
//! vector (SC-05); every text of a page through `site_html.escape` (SC-04); nothing of a test
//! build reaches the site (SC-10).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const html = @import("site_html.zig");
const md = @import("site_md.zig");
const css = @import("site_css.zig");

pub const Tag = struct { name: []const u8, date: []const u8, subject: []const u8 };

/// WS-08: the lines `<tag> <date> <subject>` of `git for-each-ref`, the `v` tags newest first.
pub fn tags(arena: std.mem.Allocator, text: []const u8) ![]const Tag {
    var out: std.ArrayList(Tag) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |l| {
        var f = std.mem.splitScalar(u8, l, ' ');
        const name = f.next() orelse continue;
        const date = f.next() orelse continue;
        if (!releaseTag(name) or date.len != 10) continue;
        try out.append(arena, .{ .name = name, .date = date, .subject = f.rest() });
    }
    std.mem.sort(Tag, out.items, {}, newer);
    return out.items;
}

fn newer(_: void, a: Tag, b: Tag) bool {
    return std.mem.order(u8, a.date, b.date) == .gt or
        (std.mem.eql(u8, a.date, b.date) and std.mem.order(u8, a.name, b.name) == .gt);
}

fn releaseTag(t: []const u8) bool {
    if (t.len < 6 or t[0] != 'v') return false;
    var n: usize = 0;
    var it = std.mem.splitScalar(u8, t[1..], '.');
    while (it.next()) |p| : (n += 1) {
        if (p.len == 0) return false;
        for (p) |c| if (!std.ascii.isDigit(c)) return false;
    }
    return n == 3;
}

/// WS-08: `<increment> <title>` of each row of `release` (`MAJOR.MINOR`) in the plan's
/// status table, in the table's order; the title is Markdown, rendered later.
pub fn increments(
    arena: std.mem.Allocator,
    plan: []const u8,
    release: []const u8,
) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, plan, '\n');
    while (lines.next()) |l| {
        if (!std.mem.startsWith(u8, l, "| D")) continue;
        var cells = std.mem.splitScalar(u8, l[1..], '|');
        const id = std.mem.trim(u8, cells.next() orelse continue, " ");
        const rel = std.mem.trim(u8, cells.next() orelse continue, " ");
        const title = std.mem.trim(u8, cells.next() orelse continue, " ");
        if (!std.mem.eql(u8, rel, release)) continue;
        try out.append(arena, try std.fmt.allocPrint(arena, "{s} {s}", .{ id, title }));
    }
    return out.items;
}

pub const Sum = struct { hex: [64]u8, name: []const u8 };

/// WS-02: the lines `<sha256>  <name>` of `SHA256SUMS`; any other line is left out.
pub fn sums(arena: std.mem.Allocator, text: []const u8) ![]const Sum {
    var out: std.ArrayList(Sum) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |l| {
        if (l.len < 67 or !std.mem.eql(u8, l[64..66], "  ")) continue;
        var s: Sum = .{ .hex = undefined, .name = l[66..] };
        for (l[0..64], 0..) |c, i| {
            if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) break;
            s.hex[i] = c;
        } else try out.append(arena, s);
    }
    return out.items;
}

/// RP-04: the host of an `https://` address, or null.
pub fn hostOf(url: []const u8) ?[]const u8 {
    const https = "https://";
    // 08-pipeline RL-09: the rehearsal's address, `http://127.0.0.1:<port>/`.
    const loopback = "http://127.0.0.1:";
    const scheme = if (std.mem.startsWith(u8, url, https))
        https
    else if (std.mem.startsWith(u8, url, loopback) and url.len > loopback.len + 1 and
        std.ascii.isDigit(url[loopback.len]))
        "http://"
    else
        return null;
    const rest = url[scheme.len..];
    const end = std.mem.indexOfScalar(u8, rest, '/') orelse rest.len;
    return if (end == 0) null else rest[0..end];
}

pub const Options = struct {
    root: []const u8,
    out: []const u8,
    /// `MAJOR.MINOR`, as in the images' names.
    version: []const u8,
    /// 08-pipeline RL-05: the full version, the directory of the images; `version` without it.
    release: ?[]const u8 = null,
    /// RP-04: the repository's address, under which the images are published.
    repo_url: []const u8,
    /// WS-02: the text of the release's `SHA256SUMS`, or null.
    sums: ?[]const u8,
    /// WS-08: the output of `git for-each-ref`, or null to run git.
    tags: ?[]const u8,
};

const Ctx = struct {
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    o: Options,
    src: Io.Dir,
    out: Io.Dir,
    host: []const u8,
    files: std.ArrayList([]const u8) = .empty,

    fn read(c: *Ctx, path: []const u8) ![]const u8 {
        return c.src.readFileAlloc(c.io, path, c.arena, .limited(16 << 20));
    }

    fn write(c: *Ctx, path: []const u8, data: []const u8) !void {
        if (std.fs.path.dirname(path)) |d| try c.out.createDirPath(c.io, d);
        try c.out.writeFile(c.io, .{ .sub_path = path, .data = data });
        try c.files.append(c.arena, path);
    }

    /// One page: `body` inside the frame of WS-04.
    fn page(c: *Ctx, path: []const u8, title: []const u8, body: []const u8) !void {
        var w: Io.Writer.Allocating = .init(c.arena);
        try html.page(&w.writer, title, c.o.version, body);
        try c.write(path, w.written());
    }

    /// A page from a Markdown file of the repository (WS-05).
    fn mdPage(c: *Ctx, path: []const u8, title: []const u8, source: []const u8) !void {
        var w: Io.Writer.Allocating = .init(c.arena);
        try md.render(&w.writer, try c.read(source), c.host);
        try c.page(path, title, w.written());
    }
};

const editions = [_][3][]const u8{
    .{ "desktop", "Desktop", "screens/desktop.png" },
    .{ "server", "Server", "screens/installer-language.png" },
};

/// WS-02: the home: the introduction of `site/index.md`, one card per edition.
fn home(c: *Ctx) !void {
    var w: Io.Writer.Allocating = .init(c.arena);
    try md.render(&w.writer, try c.read("site/index.md"), c.host);
    try w.writer.writeAll("<section class=\"editions\">\n");
    for (editions) |e| {
        try w.writer.print("<figure class=\"edition\">\n<img src=\"{s}\" alt=\"", .{e[2]});
        try html.escape(&w.writer, e[1]);
        try w.writer.print(" edition\" />\n<figcaption><p><strong>{s}</strong></p>\n", .{e[1]});
        try w.writer.print("<p><a class=\"button\" href=\"download.html\">Download {s}</a>" ++
            "</p></figcaption>\n</figure>\n", .{e[1]});
    }
    try w.writer.writeAll("</section>\n");
    try c.page("index.html", "Home", w.written());
}

/// WS-02: each image, its checksum when known, the sums and their signature.
fn downloads(c: *Ctx) !void {
    var w: Io.Writer.Allocating = .init(c.arena);
    const v = c.o.version;
    const dir = c.o.release orelse v;
    const base = try std.fmt.allocPrint(c.arena, "{s}images/{s}/", .{ c.o.repo_url, dir });
    const known = if (c.o.sums) |s| try sums(c.arena, s) else &.{};
    try w.writer.print("<h1>Download Zethro OS {s}</h1>\n", .{v});
    try w.writer.writeAll("<table>\n<thead>\n<tr><th>Edition</th><th>Image</th>" ++
        "<th>SHA-256</th></tr>\n</thead>\n<tbody>\n");
    for (editions) |e| {
        const iso = "zethro-os-{s}-{s}-amd64.iso";
        const name = try std.fmt.allocPrint(c.arena, iso, .{ v, e[0] });
        try w.writer.print("<tr><td>{s}</td><td>", .{e[1]});
        try link(&w.writer, c, try std.fmt.allocPrint(c.arena, "{s}{s}", .{ base, name }), name);
        try w.writer.writeAll("</td><td><code>");
        for (known) |s| if (std.mem.eql(u8, s.name, name)) try w.writer.writeAll(&s.hex);
        try w.writer.writeAll("</code></td></tr>\n");
    }
    try w.writer.writeAll("</tbody>\n</table>\n<p>");
    const all = try std.fmt.allocPrint(c.arena, "{s}SHA256SUMS", .{base});
    try link(&w.writer, c, all, "SHA256SUMS");
    try w.writer.writeAll(" and its signature ");
    const sig = try std.fmt.allocPrint(c.arena, "{s}SHA256SUMS.sig", .{base});
    try link(&w.writer, c, sig, "SHA256SUMS.sig");
    try w.writer.writeAll(", with the release key ");
    const key = try std.fmt.allocPrint(c.arena, "{s}zethro-archive-keyring.pgp", .{base});
    try link(&w.writer, c, key, "zethro-archive-keyring.pgp");
    try w.writer.writeAll(" and the verifier ");
    const vname = try std.fmt.allocPrint(c.arena, "zethro-verify-{s}-amd64", .{dir});
    try link(&w.writer, c, try std.fmt.allocPrint(c.arena, "{s}{s}", .{ base, vname }), vname);
    try w.writer.writeAll(".</p>\n");
    try md.render(&w.writer, try c.read("site/download.md"), c.host);
    try c.page("download.html", "Download", w.written());
}

fn link(w: *Io.Writer, c: *Ctx, target: []const u8, text: []const u8) !void {
    if (!html.linkOk(target, c.host)) return html.escape(w, text);
    try w.writeAll("<a href=\"");
    try html.escape(w, target);
    try w.writeAll("\">");
    try html.escape(w, text);
    try w.writeAll("</a>");
}

/// The screenshots of `site/screens/`, by name, copied and shown.
fn screens(c: *Ctx) !void {
    var dir = try c.src.openDir(c.io, "site/screens", .{ .iterate = true });
    defer dir.close(c.io);
    var names: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(c.io)) |e| {
        const png = e.kind == .file and std.mem.endsWith(u8, e.name, ".png");
        if (png and html.linkOk(e.name, c.host))
            try names.append(c.arena, try c.arena.dupe(u8, e.name));
    }
    std.mem.sort([]const u8, names.items, {}, lessThan);
    var w: Io.Writer.Allocating = .init(c.arena);
    try w.writer.writeAll("<h1>Screenshots</h1>\n");
    for (names.items) |n| {
        const path = try std.fmt.allocPrint(c.arena, "screens/{s}", .{n});
        try c.write(path, try c.read(try std.fmt.allocPrint(c.arena, "site/{s}", .{path})));
        const label = n[0 .. n.len - ".png".len];
        try w.writer.print("<figure>\n<img src=\"{s}\" alt=\"", .{path});
        try html.escape(&w.writer, label);
        try w.writer.writeAll("\" />\n<figcaption>");
        try html.escape(&w.writer, label);
        try w.writer.writeAll("</figcaption>\n</figure>\n");
    }
    try c.page("screens.html", "Screenshots", w.written());
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

/// WS-08: the tags from git, or the text given.
fn changelog(c: *Ctx) !void {
    const text = c.o.tags orelse blk: {
        const format = "--format=%(refname:short) %(creatordate:short) %(subject)";
        const argv = &.{ "git", "-C", c.o.root, "for-each-ref", format, "refs/tags/v*" };
        const res = std.process.run(c.gpa, c.io, .{ .argv = argv }) catch break :blk "";
        defer c.gpa.free(res.stdout);
        defer c.gpa.free(res.stderr);
        break :blk if (res.term.success()) try c.arena.dupe(u8, res.stdout) else "";
    };
    var w: Io.Writer.Allocating = .init(c.arena);
    try w.writer.writeAll("<h1>Changelog</h1>\n");
    const list = try tags(c.arena, text);
    if (list.len == 0) try w.writer.writeAll("<p>No release is tagged yet.</p>\n");
    const plan = try c.read("docs/execution_plan.md");
    for (list) |t| {
        try w.writer.writeAll("<h2>");
        try html.escape(&w.writer, t.name);
        try w.writer.writeAll("</h2>\n<p>");
        try html.escape(&w.writer, t.date);
        try w.writer.writeAll("</p>\n");
        // The release `MAJOR.MINOR` of `vMAJOR.MINOR.PATCH`.
        const release = t.name[1..std.mem.lastIndexOfScalar(u8, t.name, '.').?];
        var items: Io.Writer.Allocating = .init(c.arena);
        for (try increments(c.arena, plan, release)) |i|
            try items.writer.print("- {s}\n", .{i});
        try md.render(&w.writer, items.written(), c.host);
    }
    try c.page("changelog.html", "Changelog", w.written());
}

/// WS-01, WS-06: the site in `out`; returns the number of files written.
pub fn run(gpa: std.mem.Allocator, arena: std.mem.Allocator, io: Io, o: Options) !usize {
    const cwd = Io.Dir.cwd();
    try cwd.deleteTree(io, o.out);
    var out = try cwd.createDirPathOpen(io, o.out, .{});
    defer out.close(io);
    var src = try cwd.openDir(io, o.root, .{});
    defer src.close(io);
    const host = hostOf(o.repo_url) orelse return error.BadRepositoryAddress;
    var c: Ctx = .{
        .gpa = gpa,
        .arena = arena,
        .io = io,
        .o = o,
        .src = src,
        .out = out,
        .host = host,
    };
    var style: Io.Writer.Allocating = .init(arena);
    try css.write(&style.writer);
    try c.write("site.css", style.written());
    try c.write("zethro-mark.svg", try c.read("theme/mark/zethro-mark.svg"));
    try screens(&c);
    try home(&c);
    try downloads(&c);
    try c.mdPage("install.html", "Install guide", "docs/guides/install.md");
    try c.mdPage("user.html", "User guide", "docs/guides/user.md");
    try c.mdPage("admin.html", "Administrator guide", "docs/guides/admin.md");
    try changelog(&c);
    return check(&c);
}

/// WS-06: every page of the site checked; the first findings printed by the caller.
fn check(c: *Ctx) !usize {
    var bad: usize = 0;
    for (c.files.items) |f| {
        if (!std.mem.endsWith(u8, f, ".html")) continue;
        const text = try c.out.readFileAlloc(c.io, f, c.arena, .limited(16 << 20));
        const found = try html.check(c.arena, text, c.files.items);
        for (found) |m| std.log.err("{s}: {s}", .{ f, m });
        bad += found.len;
    }
    if (bad > 0) return error.PageCheckFailed;
    return c.files.items.len;
}

const Opt = enum { root, out, version, release, repo, sums };

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [1024]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    const o = parse(init.io, arena, argv[1..]) catch |err| {
        try w.print("site: {t}\nusage: site --root DIR --out DIR --version M.N --repo URL" ++
            " [--release X.Y.Z] [--sums SHA256SUMS]\n", .{err});
        try w.flush();
        return 2;
    };
    const n = run(init.gpa, arena, init.io, o) catch |err| {
        try w.print("site: failed: {t}\n", .{err});
        try w.flush();
        return 1;
    };
    try w.print("site: {d} files in {s}\n", .{ n, o.out });
    try w.flush();
    return 0;
}

fn parse(io: Io, arena: std.mem.Allocator, argv: []const []const u8) !Options {
    const raw = try args.pairs(Opt, argv);
    const sums_text: ?[]const u8 = if (raw.get(.sums)) |p|
        try Io.Dir.cwd().readFileAlloc(io, try args.path(p), arena, .limited(1 << 20))
    else
        null;
    return .{
        .root = try args.path(try args.need(raw.get(.root))),
        .out = try args.path(try args.need(raw.get(.out))),
        .version = try args.path(try args.need(raw.get(.version))),
        .release = if (raw.get(.release)) |r| try args.path(r) else null,
        .repo_url = try args.need(raw.get(.repo)),
        .sums = sums_text,
        .tags = null,
    };
}

test {
    _ = @import("site_test.zig");
}
