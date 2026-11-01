// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `site_html.zig` (08-pipeline WS-03, WS-04, WS-06), kept apart so each file
//! stays within STANDARD CS-04.

const std = @import("std");
const html = @import("site_html.zig");

const testing = std.testing;

fn escaped(s: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    try html.escape(&out.writer, s);
    return out.toOwnedSlice();
}

test "escape: the five characters of WS-03, the rest as given" {
    const e = try escaped("a < b && c > \"d\" 'e'");
    defer testing.allocator.free(e);
    try testing.expectEqualStrings("a &lt; b &amp;&amp; c &gt; &quot;d&quot; &#39;e&#39;", e);
}

test "links: pages of the site and the repository's host; nothing else" {
    const host = "repo.zethro.invalid";
    try testing.expect(html.linkOk("install.html", host));
    try testing.expect(html.linkOk("screens/desktop.png", host));
    try testing.expect(html.linkOk("https://repo.zethro.invalid/images/0.9/SHA256SUMS", host));
    try testing.expect(!html.linkOk("../etc/passwd", host));
    try testing.expect(!html.linkOk("javascript:alert(1)", host));
    try testing.expect(!html.linkOk("https://example.com/x", host));
    try testing.expect(!html.linkOk("http://repo.zethro.invalid/x", host));
    try testing.expect(!html.linkOk("Install.html", host));
    try testing.expect(!html.linkOk("", host));
    // 08-pipeline RL-09: plain HTTP to the rehearsal's loopback address alone.
    try testing.expect(
        html.linkOk("http://127.0.0.1:8411/images/0.9.1/SHA256SUMS", "127.0.0.1:8411"),
    );
    try testing.expect(!html.linkOk("http://127.0.0.1:8411/x", host));
    try testing.expect(!html.linkOk("https://127.0.0.1:8411/../x", "127.0.0.1:8411"));
}

fn pageOf(body: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    try html.page(&out.writer, "Install guide", "0.9", body);
    return out.toOwnedSlice();
}

/// The findings live in the page allocator, freed with the test process.
fn findings(text: []const u8, site_files: []const []const u8) ![]const []const u8 {
    return html.check(std.heap.page_allocator, text, site_files);
}

/// The pages the menu of every page links to, the stylesheet and the mark.
const files = [_][]const u8{
    "index.html",   "download.html",  "install.html", "user.html",       "admin.html",
    "screens.html", "changelog.html", "site.css",     "zethro-mark.svg",
};

test "page: the head of WS-04, the policy, the title escaped; it passes the check" {
    const p = try pageOf("<p>x &amp; y</p>");
    defer testing.allocator.free(p);
    try testing.expect(std.mem.startsWith(u8, p, "<!DOCTYPE html>\n<html lang=\"en\">"));
    try testing.expect(std.mem.indexOf(u8, p, "<meta charset=\"utf-8\" />") != null);
    try testing.expect(std.mem.indexOf(u8, p, "content=\"" ++ html.policy ++ "\"") != null);
    const referrer = "<meta name=\"referrer\" content=\"no-referrer\" />";
    try testing.expect(std.mem.indexOf(u8, p, referrer) != null);
    try testing.expectEqualStrings(
        "default-src 'none'; img-src 'self'; style-src 'self'; base-uri 'none'; form-action 'none'",
        html.policy,
    );
    try testing.expectEqual(@as(usize, 0), (try findings(p, &files)).len);
}

test "check: a script, a style or on attribute, an image without alt, a broken link fail" {
    const bad = [_][]const u8{
        "<script src=\"x.js\"></script>",
        "<p style=\"color:red\">x</p>",
        "<p onclick=\"x\">x</p>",
        "<img src=\"zethro-mark.svg\" />",
        "<a href=\"missing.html\">x</a>",
        "<p>unclosed",
        "<p>a < b</p>",
        "<p>a & b</p>",
        "<blink>x</blink>",
    };
    for (bad) |b| {
        const p = try pageOf(b);
        defer testing.allocator.free(p);
        try testing.expect((try findings(p, &files)).len > 0);
    }
}

test "check: a page without the policy or the charset fails" {
    const p = "<!DOCTYPE html>\n<html lang=\"en\"><head><title>x</title></head>" ++
        "<body></body></html>\n";
    try testing.expect((try findings(p, &files)).len >= 2);
}
