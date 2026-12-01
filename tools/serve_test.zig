// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `serve.zig` (09-testing MX-09), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const serve = @import("serve.zig");

const testing = std.testing;

test "requestLine: GET and HEAD of a safe path; anything else refused" {
    const g = try serve.requestLine("GET /dists/zethro/InRelease HTTP/1.1");
    try testing.expect(!g.head);
    try testing.expectEqualStrings("dists/zethro/InRelease", g.path);
    const deb = "/pool/main/z/zethro-setup/zethro-setup_0.7.0_amd64.deb";
    const h = try serve.requestLine("HEAD " ++ deb ++ " HTTP/1.1");
    try testing.expect(h.head);
    // E, D07.2: apt writes `+` as `%2b`; an encoded allowed character is decoded first.
    var buf: [256]u8 = undefined;
    const plus = "GET /pool/z/zethro-setup_0.7.0%2bt1_amd64.deb HTTP/1.1";
    const enc = try serve.requestLineBuf(&buf, plus);
    try testing.expectEqualStrings("pool/z/zethro-setup_0.7.0+t1_amd64.deb", enc.path);
    for ([_][]const u8{
        "GET /dists%2fzethro/Release HTTP/1.1",
        "GET /dists/%2e%2e/x HTTP/1.1",
        "GET /dists/a%20b HTTP/1.1",
        "GET /dists/a%2 HTTP/1.1",
        "GET /dists/a%zz HTTP/1.1",
    }) |bad| try testing.expectError(error.BadRequest, serve.requestLineBuf(&buf, bad));
    for ([_][]const u8{
        "POST /dists/zethro/InRelease HTTP/1.1",
        "GET /../etc/passwd HTTP/1.1",
        "GET /dists/../../x HTTP/1.1",
        "GET /dists/zethro/%2e%2e/x HTTP/1.1",
        "GET dists/zethro/InRelease HTTP/1.1",
        "GET http://10.0.2.100/dists/zethro/InRelease HTTP/1.1",
        "GET /dists//zethro HTTP/1.1",
        "GET /dists/zethro/InRelease?x=1 HTTP/1.1",
        "GET /dists/zethro/InRelease HTTP/1.0 x",
        "GET /dists/zethro/InRelease",
        "GET / HTTP/1.1",
        "",
    }) |line| try testing.expectError(error.BadRequest, serve.requestLine(line));
}

test "the status line and headers: length, no caching, the connection kept for apt" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try serve.header(&out.writer, .ok, 539);
    try testing.expectEqualStrings(
        "HTTP/1.1 200 OK\r\nContent-Length: 539\r\nContent-Type: application/octet-stream\r\n" ++
            "Connection: keep-alive\r\n\r\n",
        out.written(),
    );
    var nf: Io.Writer.Allocating = .init(testing.allocator);
    defer nf.deinit();
    try serve.header(&nf.writer, .not_found, 0);
    try testing.expect(std.mem.startsWith(u8, nf.written(), "HTTP/1.1 404 Not Found\r\n"));
    var bad: Io.Writer.Allocating = .init(testing.allocator);
    defer bad.deinit();
    try serve.header(&bad.writer, .bad_request, 0);
    try testing.expect(std.mem.indexOf(u8, bad.written(), "Connection: close\r\n") != null);
}

test "serveAll: two requests on one connection, a file and a missing one, then a bad one" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(testing.io, "dists/zethro");
    try tmp.dir.writeFile(testing.io, .{
        .sub_path = "dists/zethro/Release",
        .data = "Suite: zethro\n",
    });
    const input = "GET /dists/zethro/Release HTTP/1.1\r\nHost: 10.0.2.100\r\n\r\n" ++
        "HEAD /dists/zethro/Missing HTTP/1.1\r\nHost: 10.0.2.100\r\n\r\n" ++
        "GET /../x HTTP/1.1\r\n\r\n" ++
        "GET /dists/zethro/Release HTTP/1.1\r\n\r\n";
    var in: Io.Reader = .fixed(input);
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try serve.serveAll(testing.io, tmp.dir, &in, &out.writer);
    const got = out.written();
    try testing.expect(std.mem.startsWith(u8, got, "HTTP/1.1 200 OK\r\nContent-Length: 14\r\n"));
    try testing.expect(std.mem.indexOf(u8, got, "\r\n\r\nSuite: zethro\n") != null);
    try testing.expect(std.mem.indexOf(u8, got, "HTTP/1.1 404 Not Found\r\n") != null);
    try testing.expect(std.mem.indexOf(u8, got, "HTTP/1.1 400 Bad Request\r\n") != null);
    // A bad request closes the connection: the fourth request is not answered.
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, got, "Suite: zethro"));
}

test "serveAll: a directory or a link is not a file to serve" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(testing.io, "dists/zethro");
    try tmp.dir.symLink(testing.io, "/etc/hostname", "dists/link", .{});
    const input = "GET /dists/zethro HTTP/1.1\r\n\r\nGET /dists/link HTTP/1.1\r\n\r\n";
    var in: Io.Reader = .fixed(input);
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try serve.serveAll(testing.io, tmp.dir, &in, &out.writer);
    try testing.expectEqual(@as(usize, 2), std.mem.count(u8, out.written(), "404 Not Found"));
}
