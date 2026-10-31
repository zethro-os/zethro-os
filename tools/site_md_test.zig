// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `site_md.zig` (08-pipeline WS-05), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const md = @import("site_md.zig");

const testing = std.testing;
const host = "repo.zethro.invalid";

fn render(text: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    try md.render(&out.writer, text, host);
    return out.toOwnedSlice();
}

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

test "headings, paragraphs joined, lists" {
    const h = try render("# Install guide\n\nOne line\nand the next.\n\n## Steps\n\n" ++
        "- first\n- second\n\n1. one\n2. two\n");
    defer testing.allocator.free(h);
    try testing.expect(has(h, "<h1>Install guide</h1>"));
    try testing.expect(has(h, "<p>One line and the next.</p>"));
    try testing.expect(has(h, "<h2>Steps</h2>"));
    try testing.expect(has(h, "<ul>\n<li>first</li>\n<li>second</li>\n</ul>"));
    try testing.expect(has(h, "<ol>\n<li>one</li>\n<li>two</li>\n</ol>"));
}

test "code blocks keep their text, escaped; inline code, strong, links" {
    const h = try render("```\n$ sudo nft list ruleset <x>\n```\n\n" ++
        "Run `zethro-doctor` **now**, see [admin](admin.md) or [mail](mailto:x).\n");
    defer testing.allocator.free(h);
    try testing.expect(has(h, "<pre><code>$ sudo nft list ruleset &lt;x&gt;\n</code></pre>"));
    try testing.expect(has(h, "<code>zethro-doctor</code>"));
    try testing.expect(has(h, "<strong>now</strong>"));
    // WS-03: a guide's link to another guide becomes its page; other targets are text.
    try testing.expect(has(h, "<a href=\"admin.html\">admin</a>"));
    try testing.expect(!has(h, "mailto"));
    try testing.expect(has(h, "mail"));
}

test "tables: a header row, the separator, the rows; cells escaped" {
    const h = try render("| # | Question |\n|---|---|\n| 1 | Language & keyboard |\n");
    defer testing.allocator.free(h);
    try testing.expect(has(h, "<table>\n<thead>\n<tr><th>#</th><th>Question</th></tr>\n</thead>"));
    try testing.expect(has(h, "<tr><td>1</td><td>Language &amp; keyboard</td></tr>"));
}

test "anything else is text, escaped: no HTML passes through" {
    const h = try render("<script>alert(1)</script> and *this*\n");
    defer testing.allocator.free(h);
    try testing.expect(!has(h, "<script>"));
    try testing.expect(has(h, "&lt;script&gt;"));
}
