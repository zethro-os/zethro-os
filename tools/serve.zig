// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `repo-serve ROOT` (09-testing MX-09): the runner's file server for the test repository.
//! QEMU starts it for each connection the guest opens to 10.0.2.100:80 (`guestfwd`), with
//! the connection on standard input and output; it answers GET and HEAD of regular files
//! under ROOT, one request after the other, until the guest closes the connection.
//!
//! Invariants: a path is served only after `requestLine` accepted it, from an allow-list of
//! characters, without `..` or an empty segment (SC-01); a link or a directory is never
//! served; a malformed request ends the connection; nothing is written but to the connection.

const std = @import("std");
const Io = std.Io;

pub const Request = struct { head: bool, path: []const u8 };

pub const Status = enum {
    ok,
    not_found,
    bad_request,

    fn line(s: Status) []const u8 {
        return switch (s) {
            .ok => "200 OK",
            .not_found => "404 Not Found",
            .bad_request => "400 Bad Request",
        };
    }
};

const max_line = 1024;
const max_file = 256 * 1024 * 1024;

/// `GET /path HTTP/1.1` or `HEAD /path HTTP/1.1`; the path without its leading `/`.
pub fn requestLine(line: []const u8) error{BadRequest}!Request {
    var words = std.mem.splitScalar(u8, line, ' ');
    const method = words.next() orelse return error.BadRequest;
    const target = words.next() orelse return error.BadRequest;
    const version = words.next() orelse return error.BadRequest;
    if (words.next() != null or !std.mem.eql(u8, version, "HTTP/1.1")) return error.BadRequest;
    const head = std.mem.eql(u8, method, "HEAD");
    if (!head and !std.mem.eql(u8, method, "GET")) return error.BadRequest;
    if (target.len < 2 or target[0] != '/') return error.BadRequest;
    const path = target[1..];
    for (path) |c| {
        const other = std.mem.indexOfScalar(u8, "/._+~-", c) != null;
        if (!std.ascii.isAlphanumeric(c) and !other) return error.BadRequest;
    }
    var segments = std.mem.splitScalar(u8, path, '/');
    while (segments.next()) |s| {
        const dots = std.mem.eql(u8, s, "..") or std.mem.eql(u8, s, ".");
        if (s.len == 0 or dots) return error.BadRequest;
    }
    return .{ .head = head, .path = path };
}

/// As `requestLine`, after a `%XX` that stands for an allowed character other than `/` is
/// decoded into `buf` (E, D07.2: apt writes `+` as `%2b`); the path is `buf`'s.
pub fn requestLineBuf(buf: []u8, line: []const u8) error{BadRequest}!Request {
    var n: usize = 0;
    var i: usize = 0;
    while (i < line.len) : (i += 1) {
        var c = line[i];
        if (c == '%') {
            if (i + 2 >= line.len) return error.BadRequest;
            c = std.fmt.parseInt(u8, line[i + 1 .. i + 3], 16) catch return error.BadRequest;
            const other = std.mem.indexOfScalar(u8, "._+~-", c) != null;
            if (!std.ascii.isAlphanumeric(c) and !other) return error.BadRequest;
            i += 2;
        }
        if (n == buf.len) return error.BadRequest;
        buf[n] = c;
        n += 1;
    }
    return requestLine(buf[0..n]);
}

/// The status line and headers of a response with `len` bytes of body.
pub fn header(w: *Io.Writer, s: Status, len: u64) Io.Writer.Error!void {
    const connection = if (s == .bad_request) "close" else "keep-alive";
    try w.print(
        "HTTP/1.1 {s}\r\nContent-Length: {d}\r\nContent-Type: application/octet-stream\r\n" ++
            "Connection: {s}\r\n\r\n",
        .{ s.line(), len, connection },
    );
}

/// Answers the requests of one connection until it ends or a request is malformed.
pub fn serveAll(io: Io, root: Io.Dir, in: *Io.Reader, out: *Io.Writer) !void {
    while (true) {
        const line = readLine(in) catch |err| switch (err) {
            error.EndOfStream => return,
            else => return badRequest(out),
        };
        var path_buf: [max_line]u8 = undefined;
        const req = requestLineBuf(&path_buf, line) catch return badRequest(out);
        // The headers: none is needed; read up to the blank line.
        while (true) {
            const h = readLine(in) catch return badRequest(out);
            if (h.len == 0) break;
        }
        try answer(io, root, req, out);
        try out.flush();
    }
}

fn badRequest(out: *Io.Writer) !void {
    try header(out, .bad_request, 0);
    try out.flush();
}

/// One line without its CR LF; a line over `max_line` is an error.
fn readLine(in: *Io.Reader) ![]const u8 {
    const line = in.takeDelimiterInclusive('\n') catch |err| switch (err) {
        error.StreamTooLong => return error.BadRequest,
        else => |e| return e,
    };
    if (line.len > max_line) return error.BadRequest;
    return std.mem.trimEnd(u8, line, "\r\n");
}

fn answer(io: Io, root: Io.Dir, req: Request, out: *Io.Writer) !void {
    const st = root.statFile(io, req.path, .{ .follow_symlinks = false }) catch
        return header(out, .not_found, 0);
    if (st.kind != .file or st.size > max_file) return header(out, .not_found, 0);
    const data = root.readFileAlloc(io, req.path, std.heap.page_allocator, .limited(max_file)) catch
        return header(out, .not_found, 0);
    defer std.heap.page_allocator.free(data);
    try header(out, .ok, data.len);
    if (!req.head) try out.writeAll(data);
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(arena);
    if (argv.len != 2) return 2;
    var root = try Io.Dir.cwd().openDir(init.io, argv[1], .{});
    defer root.close(init.io);
    var in_buf: [4096]u8 = undefined;
    var out_buf: [64 * 1024]u8 = undefined;
    var stdin: Io.File.Reader = .init(.stdin(), init.io, &in_buf);
    var stdout: Io.File.Writer = .init(.stdout(), init.io, &out_buf);
    try serveAll(init.io, root, &stdin.interface, &stdout.interface);
    return 0;
}

test {
    _ = @import("serve_test.zig");
}
