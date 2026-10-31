// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The HTML of the website (08-pipeline WS-03, WS-04, WS-06): the one encoder, the links a
//! page may hold, the frame of every page with its policy, and the check every page passes
//! before the site is done.
//!
//! Invariants: every text and attribute value written through `escape` (SC-04); a link only
//! after `linkOk`; the check reads the pages as text and runs nothing.

const std = @import("std");
const Io = std.Io;

/// WS-04: the Content-Security-Policy every page carries, since GitHub Pages sets no header.
pub const policy = "default-src 'none'; img-src 'self'; style-src 'self'; base-uri 'none'; " ++
    "form-action 'none'";

/// WS-03: `&`, `<`, `>`, `"` and `'` as entities, everything else as given.
pub fn escape(w: *Io.Writer, s: []const u8) Io.Writer.Error!void {
    for (s) |c| switch (c) {
        '&' => try w.writeAll("&amp;"),
        '<' => try w.writeAll("&lt;"),
        '>' => try w.writeAll("&gt;"),
        '"' => try w.writeAll("&quot;"),
        '\'' => try w.writeAll("&#39;"),
        else => try w.writeByte(c),
    };
}

/// WS-03: a relative path of the site, or an `https://` address of the repository's host.
pub fn linkOk(target: []const u8, host: []const u8) bool {
    const https = "https://";
    // 08-pipeline RL-09: the rehearsal's loopback address is plain HTTP.
    const scheme = if (std.mem.startsWith(u8, host, "127.0.0.1:")) "http://" else https;
    if (std.mem.startsWith(u8, target, scheme)) {
        const rest = target[scheme.len..];
        if (!std.mem.startsWith(u8, rest, host)) return false;
        const after = rest[host.len..];
        return after.len == 0 or (after[0] == '/' and localPath(after[1..], true, true));
    }
    return localPath(target, false, false);
}

/// A path of the site is lower case; one on the repository's host may hold capitals, as
/// `SHA256SUMS`.
fn localPath(p: []const u8, empty_ok: bool, upper_ok: bool) bool {
    if (p.len == 0) return empty_ok;
    if (p[0] == '/' or std.mem.indexOf(u8, p, "..") != null) return false;
    for (p) |c| if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and
        !(upper_ok and std.ascii.isUpper(c)) and
        c != '.' and c != '-' and c != '_' and c != '/') return false;
    return true;
}

pub const pages = [_][2][]const u8{
    .{ "index.html", "Home" },                .{ "download.html", "Download" },
    .{ "install.html", "Install" },           .{ "user.html", "User guide" },
    .{ "admin.html", "Administrator guide" }, .{ "screens.html", "Screenshots" },
    .{ "changelog.html", "Changelog" },
};

/// WS-04: one page: the head with its policy, the header with the mark and the menu, `body`
/// (already HTML, written by this file's callers through `escape`), the footer.
pub fn page(w: *Io.Writer, title: []const u8, version: []const u8, body: []const u8) !void {
    try w.writeAll("<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\" />\n");
    // The policy is a constant without `"` or `&`, its quotes as browsers read them.
    try w.writeAll("<meta http-equiv=\"Content-Security-Policy\" content=\"" ++ policy ++
        "\" />\n<meta name=\"referrer\" content=\"no-referrer\" />\n");
    try w.writeAll("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\" />\n");
    try w.writeAll("<title>");
    try escape(w, title);
    try w.writeAll(" - Zethro OS</title>\n<link rel=\"stylesheet\" href=\"site.css\" />\n");
    try w.writeAll("<link rel=\"icon\" href=\"zethro-mark.svg\" />\n</head>\n<body>\n<header>\n");
    try w.writeAll("<a class=\"brand\" href=\"index.html\"><img src=\"zethro-mark.svg\" " ++
        "alt=\"\" width=\"32\" height=\"32\" /> Zethro <span class=\"muted\">OS</span></a>\n");
    try w.writeAll("<nav>\n");
    for (pages[1..]) |p| {
        try w.print("<a href=\"{s}\">", .{p[0]});
        try escape(w, p[1]);
        try w.writeAll("</a>\n");
    }
    try w.writeAll("</nav>\n</header>\n<main>\n");
    try w.writeAll(body);
    try w.writeAll("</main>\n<footer><p>Zethro OS ");
    try escape(w, version);
    try w.writeAll(". No script, no tracking.</p></footer>\n</body>\n</html>\n");
}

const elements = [_][]const u8{
    "html",   "head",  "body",    "meta",   "link",       "title", "header", "nav", "main",
    "footer", "h1",    "h2",      "h3",     "p",          "ul",    "ol",     "li",  "pre",
    "code",   "table", "thead",   "tbody",  "tr",         "th",    "td",     "a",   "img",
    "strong", "span",  "section", "figure", "figcaption",
};
const void_elements = [_][]const u8{ "meta", "link", "img" };
const attributes = [_][]const u8{
    "lang",  "charset", "http-equiv", "content", "name", "rel", "href", "src", "alt", "class",
    "width", "height",
};

fn among(list: []const []const u8, s: []const u8) bool {
    for (list) |x| if (std.mem.eql(u8, x, s)) return true;
    return false;
}

const Checker = struct {
    gpa: std.mem.Allocator,
    files: []const []const u8,
    out: std.ArrayList([]const u8) = .empty,
    stack: std.ArrayList([]const u8) = .empty,
    charset: bool = false,
    csp: bool = false,
    referrer: bool = false,

    fn add(k: *Checker, comptime fmt: []const u8, a: anytype) !void {
        try k.out.append(k.gpa, try std.fmt.allocPrint(k.gpa, fmt, a));
    }

    fn resolves(k: *Checker, target: []const u8) bool {
        if (std.mem.startsWith(u8, target, "https://")) return true;
        // 08-pipeline RL-09: the rehearsal's loopback address, which `linkOk` admitted.
        if (std.mem.startsWith(u8, target, "http://127.0.0.1:")) return true;
        const path = target[0 .. std.mem.indexOfScalar(u8, target, '#') orelse target.len];
        return among(k.files, path);
    }

    /// Text between tags: `<` never, `&` only as one of the encoder's entities.
    fn text(k: *Checker, t: []const u8) !void {
        var i: usize = 0;
        while (std.mem.indexOfScalarPos(u8, t, i, '&')) |at| : (i = at + 1) {
            const ok = for ([_][]const u8{ "&amp;", "&lt;", "&gt;", "&quot;", "&#39;" }) |e| {
                if (std.mem.startsWith(u8, t[at..], e)) break true;
            } else false;
            if (!ok) return k.add("a bare & in the text", .{});
        }
        if (std.mem.indexOfScalar(u8, t, '>') != null) try k.add("a bare > in the text", .{});
    }

    fn tag(k: *Checker, raw: []const u8) !void {
        if (raw.len > 0 and raw[0] == '/') {
            const name = raw[1..];
            const top = k.stack.pop() orelse return k.add("</{s}> without its start", .{name});
            if (!std.mem.eql(u8, top, name)) try k.add("</{s}> closes <{s}>", .{ name, top });
            return;
        }
        const self_closing = std.mem.endsWith(u8, raw, "/");
        const body = std.mem.trimEnd(u8, if (self_closing) raw[0 .. raw.len - 1] else raw, " ");
        const name_end = std.mem.indexOfScalar(u8, body, ' ') orelse body.len;
        const name = body[0..name_end];
        if (!among(&elements, name)) try k.add("element <{s}> not allowed", .{name});
        const is_void = among(&void_elements, name);
        if (is_void != self_closing) try k.add("<{s}> closed wrongly", .{name});
        try k.attrs(name, body[name_end..]);
        if (!is_void) try k.stack.append(k.gpa, name);
    }

    fn attrs(k: *Checker, name: []const u8, raw: []const u8) !void {
        var rest = std.mem.trim(u8, raw, " ");
        var alt = false;
        var content: []const u8 = "";
        var equiv: []const u8 = "";
        var meta_name: []const u8 = "";
        while (rest.len > 0) {
            const eq = std.mem.indexOf(u8, rest, "=\"") orelse
                return k.add("unquoted attribute", .{});
            const attr = rest[0..eq];
            const close = std.mem.indexOfScalarPos(u8, rest, eq + 2, '"') orelse
                return k.add("unclosed attribute", .{});
            const value = rest[eq + 2 .. close];
            if (std.mem.startsWith(u8, attr, "on") or std.mem.eql(u8, attr, "style"))
                try k.add("attribute {s} not allowed", .{attr})
            else if (!among(&attributes, attr)) try k.add("attribute {s} not allowed", .{attr});
            if (std.mem.eql(u8, attr, "alt")) alt = true;
            if (std.mem.eql(u8, attr, "content")) content = value;
            if (std.mem.eql(u8, attr, "http-equiv")) equiv = value;
            if (std.mem.eql(u8, attr, "name")) meta_name = value;
            if (std.mem.eql(u8, attr, "charset") and std.mem.eql(u8, value, "utf-8"))
                k.charset = true;
            if ((std.mem.eql(u8, attr, "href") or std.mem.eql(u8, attr, "src")) and
                !k.resolves(value)) try k.add("{s} {s} resolves to no file", .{ attr, value });
            rest = std.mem.trimStart(u8, rest[close + 1 ..], " ");
        }
        if (std.mem.eql(u8, name, "img") and !alt) try k.add("an image without alt", .{});
        if (std.mem.eql(u8, equiv, "Content-Security-Policy")) {
            if (std.mem.eql(u8, content, policy))
                k.csp = true
            else
                try k.add("a policy other than WS-04", .{});
        }
        if (std.mem.eql(u8, meta_name, "referrer") and std.mem.eql(u8, content, "no-referrer"))
            k.referrer = true;
    }
};

/// WS-06: the findings of one page, empty when it passes; `files` are the site's paths.
pub fn check(
    gpa: std.mem.Allocator,
    text: []const u8,
    files: []const []const u8,
) ![]const []const u8 {
    var k: Checker = .{ .gpa = gpa, .files = files };
    const doctype = "<!DOCTYPE html>\n";
    if (!std.mem.startsWith(u8, text, doctype)) try k.add("no doctype", .{});
    var i: usize = if (std.mem.startsWith(u8, text, doctype)) doctype.len else 0;
    while (i < text.len) {
        const lt = std.mem.indexOfScalarPos(u8, text, i, '<') orelse {
            try k.text(text[i..]);
            break;
        };
        try k.text(text[i..lt]);
        const gt = std.mem.indexOfScalarPos(u8, text, lt, '>') orelse {
            try k.add("an unclosed tag", .{});
            break;
        };
        const inner = text[lt + 1 .. gt];
        if (std.mem.indexOfScalar(u8, inner, '<') != null) {
            try k.add("a bare < in the text", .{});
            i = lt + 1;
            continue;
        }
        try k.tag(inner);
        i = gt + 1;
    }
    if (k.stack.getLastOrNull()) |open| try k.add("<{s}> left open", .{open});
    if (!k.charset) try k.add("no charset", .{});
    if (!k.csp) try k.add("no Content-Security-Policy (WS-04)", .{});
    if (!k.referrer) try k.add("no referrer policy", .{});
    return k.out.items;
}

test {
    _ = @import("site_html_test.zig");
}
