// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The Markdown of the website (08-pipeline WS-05): headings, paragraphs, lists, fenced code,
//! tables, and inline code, strong text and links; anything else is text.
//!
//! Invariants: every text goes through `site_html.escape` (SC-04); no HTML in the source
//! reaches the page; a link only after `site_html.linkOk`, a guide's `X.md` as its page
//! `X.html` (WS-03).

const std = @import("std");
const Io = std.Io;
const html = @import("site_html.zig");

const Block = enum { none, para, ul, ol, table };

const Renderer = struct {
    w: *Io.Writer,
    host: []const u8,
    block: Block = .none,
    first_para_line: bool = true,

    fn close(r: *Renderer) !void {
        switch (r.block) {
            .none => {},
            .para => try r.w.writeAll("</p>\n"),
            .ul => try r.w.writeAll("</ul>\n"),
            .ol => try r.w.writeAll("</ol>\n"),
            .table => try r.w.writeAll("</tbody>\n</table>\n"),
        }
        r.block = .none;
    }

    fn open(r: *Renderer, b: Block) !void {
        if (r.block == b) return;
        try r.close();
        r.block = b;
        switch (b) {
            .none => {},
            .para => {
                try r.w.writeAll("<p>");
                r.first_para_line = true;
            },
            .ul => try r.w.writeAll("<ul>\n"),
            .ol => try r.w.writeAll("<ol>\n"),
            .table => {},
        }
    }

    fn line(r: *Renderer, raw: []const u8) !void {
        const l = std.mem.trimEnd(u8, raw, " \r");
        if (l.len == 0) return r.close();
        if (heading(l)) |h| {
            try r.close();
            try r.w.print("<h{d}>", .{h.level});
            try r.inline_(h.text);
            return r.w.print("</h{d}>\n", .{h.level});
        }
        if (std.mem.startsWith(u8, l, "- ")) {
            try r.open(.ul);
            return r.item(l[2..]);
        }
        if (ordered(l)) |rest| {
            try r.open(.ol);
            return r.item(rest);
        }
        if (l[0] == '|') return r.row(l);
        try r.open(.para);
        if (!r.first_para_line) try r.w.writeByte(' ');
        r.first_para_line = false;
        try r.inline_(l);
    }

    fn item(r: *Renderer, text: []const u8) !void {
        try r.w.writeAll("<li>");
        try r.inline_(text);
        try r.w.writeAll("</li>\n");
    }

    /// A table: the first row the header, a separator of `-` skipped, the rest the body.
    fn row(r: *Renderer, l: []const u8) !void {
        const cells = std.mem.trim(u8, l, "|");
        if (std.mem.indexOfNone(u8, cells, "|- :") == null) return;
        const head = r.block != .table;
        if (head) {
            try r.close();
            r.block = .table;
            try r.w.writeAll("<table>\n<thead>\n");
        }
        try r.w.writeAll("<tr>");
        var it = std.mem.splitScalar(u8, cells, '|');
        while (it.next()) |cell| {
            try r.w.writeAll(if (head) "<th>" else "<td>");
            try r.inline_(std.mem.trim(u8, cell, " "));
            try r.w.writeAll(if (head) "</th>" else "</td>");
        }
        try r.w.writeAll("</tr>\n");
        if (head) try r.w.writeAll("</thead>\n<tbody>\n");
    }

    /// `code`, **strong** and [text](target); the rest escaped.
    fn inline_(r: *Renderer, s: []const u8) Io.Writer.Error!void {
        var i: usize = 0;
        while (i < s.len) {
            if (s[i] == '`') if (std.mem.indexOfScalarPos(u8, s, i + 1, '`')) |end| {
                try r.w.writeAll("<code>");
                try html.escape(r.w, s[i + 1 .. end]);
                try r.w.writeAll("</code>");
                i = end + 1;
                continue;
            };
            const strong = std.mem.startsWith(u8, s[i..], "**");
            if (strong) if (std.mem.indexOfPos(u8, s, i + 2, "**")) |end| {
                try r.w.writeAll("<strong>");
                try r.inline_(s[i + 2 .. end]);
                try r.w.writeAll("</strong>");
                i = end + 2;
                continue;
            };
            if (s[i] == '[') if (link(s[i..])) |l| {
                try r.anchor(l.text, l.target);
                i += l.len;
                continue;
            };
            try html.escape(r.w, s[i .. i + 1]);
            i += 1;
        }
    }

    fn anchor(r: *Renderer, text: []const u8, target: []const u8) !void {
        var buf: [256]u8 = undefined;
        const t = if (std.mem.endsWith(u8, target, ".md") and target.len < buf.len) blk: {
            const stem = target[0 .. target.len - 3];
            break :blk std.fmt.bufPrint(&buf, "{s}.html", .{stem}) catch target;
        } else target;
        if (!html.linkOk(t, r.host)) return r.inline_(text);
        try r.w.writeAll("<a href=\"");
        try html.escape(r.w, t);
        try r.w.writeAll("\">");
        try r.inline_(text);
        try r.w.writeAll("</a>");
    }
};

const Heading = struct { level: u8, text: []const u8 };

fn heading(l: []const u8) ?Heading {
    var n: u8 = 0;
    while (n < l.len and l[n] == '#') n += 1;
    if (n == 0 or n > 3 or n >= l.len or l[n] != ' ') return null;
    return .{ .level = n, .text = l[n + 1 ..] };
}

fn ordered(l: []const u8) ?[]const u8 {
    var i: usize = 0;
    while (i < l.len and std.ascii.isDigit(l[i])) i += 1;
    if (i == 0 or i + 1 >= l.len or l[i] != '.' or l[i + 1] != ' ') return null;
    return l[i + 2 ..];
}

const Link = struct { text: []const u8, target: []const u8, len: usize };

fn link(s: []const u8) ?Link {
    const close = std.mem.indexOf(u8, s, "](") orelse return null;
    const end = std.mem.indexOfScalarPos(u8, s, close + 2, ')') orelse return null;
    if (std.mem.indexOfScalar(u8, s[1..close], ']') != null) return null;
    return .{ .text = s[1..close], .target = s[close + 2 .. end], .len = end + 1 };
}

/// WS-05: `md` as HTML; links checked against the repository's `host`.
pub fn render(w: *Io.Writer, md: []const u8, host: []const u8) !void {
    var r: Renderer = .{ .w = w, .host = host };
    var lines = std.mem.splitScalar(u8, md, '\n');
    while (lines.next()) |l| {
        if (std.mem.startsWith(u8, l, "```")) {
            try r.close();
            try w.writeAll("<pre><code>");
            while (lines.next()) |c| {
                if (std.mem.startsWith(u8, c, "```")) break;
                try html.escape(w, c);
                try w.writeByte('\n');
            }
            try w.writeAll("</code></pre>\n");
            continue;
        }
        try r.line(l);
    }
    try r.close();
}

test {
    _ = @import("site_md_test.zig");
}
