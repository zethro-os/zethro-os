// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `zethro-di` (03-installer IN-11): the Zig tool the installer's scripts call, a static
//! binary that runs in the Debian installer from `/tmp`. Three commands, `disks` the units
//! of question 5 (IN-17), in `disks.zig`, and:
//!
//! - `sshkey` (IN-09): reads the answer of question 6 on standard input and writes the key
//!   line it accepted, rebuilt from the decoded key, or exits 1.
//! - `questions SYSLOG PRODUCT TEST [custom]` (IN-10, test images only): each question the
//!   frontend was given at high or critical priority with the source of its answer, the
//!   syslog written back without the debconf protocol; exit 1 when a question has no source.
//!
//! Invariants: input is untrusted until an allow-list accepted it (SC-01); the key line
//! written is built from decoded fields, never copied from the input; the syslog is replaced
//! by rename after the whole new text is written (SC-09), and no protocol line is written
//! anywhere, since the protocol carries the installer's answers (ST-06).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const disks = @import("disks.zig");
const question_audit = @import("question_audit.zig");

/// IN-09: the longest key line accepted.
pub const max_key_line = 16 * 1024;

pub const KeyError = error{ TooLong, NotOneLine, UnknownType, BadBase64, BadBlob, WeakRsa };

/// IN-09: the key types accepted, as OpenSSH names them.
pub const key_types = [_][]const u8{
    "ssh-ed25519",
    "sk-ssh-ed25519@openssh.com",
    "ecdsa-sha2-nistp256",
    "ecdsa-sha2-nistp384",
    "ecdsa-sha2-nistp521",
    "sk-ecdsa-sha2-nistp256@openssh.com",
    "ssh-rsa",
};

pub const Key = struct {
    /// One of `key_types`, static.
    kind: []const u8,
    /// The decoded key, a slice of the caller's buffer.
    blob: []const u8,
    /// The comment when it passed the allow-list, a slice of the input.
    comment: ?[]const u8,
};

/// Parses one answer of question 6 (IN-09), decoding the key into `out`.
pub fn parseKey(out: []u8, input: []const u8) KeyError!Key {
    if (input.len > max_key_line) return error.TooLong;
    var line = input;
    if (std.mem.endsWith(u8, line, "\n")) line = line[0 .. line.len - 1];
    if (std.mem.endsWith(u8, line, "\r")) line = line[0 .. line.len - 1];
    for (line) |c| if ((c < 0x20 and c != '\t') or c > 0x7e) return error.NotOneLine;
    var words = std.mem.tokenizeAny(u8, line, " \t");
    const given = words.next() orelse return error.UnknownType;
    const kind = for (key_types) |t| {
        if (std.mem.eql(u8, t, given)) break t;
    } else return error.UnknownType;
    const b64 = words.next() orelse return error.BadBase64;
    const dec = std.base64.standard.Decoder;
    const size = dec.calcSizeForSlice(b64) catch return error.BadBase64;
    if (size > out.len) return error.TooLong;
    dec.decode(out[0..size], b64) catch return error.BadBase64;
    const blob = out[0..size];
    try checkBlob(kind, blob);
    const rest = std.mem.trim(u8, words.rest(), " \t");
    return .{ .kind = kind, .blob = blob, .comment = comment(rest) };
}

/// The length-prefixed fields of an OpenSSH key blob (RFC 4253 sec. 6.6).
const Fields = struct {
    rest: []const u8,

    fn next(f: *Fields) KeyError![]const u8 {
        if (f.rest.len < 4) return error.BadBlob;
        const n = std.mem.readInt(u32, f.rest[0..4], .big);
        if (n > f.rest.len - 4) return error.BadBlob;
        const field = f.rest[4..][0..n];
        f.rest = f.rest[4 + n ..];
        return field;
    }
};

/// IN-09: the blob names `kind` first, holds the fields of its type, and nothing after them.
fn checkBlob(kind: []const u8, blob: []const u8) KeyError!void {
    var f: Fields = .{ .rest = blob };
    if (!std.mem.eql(u8, try f.next(), kind)) return error.BadBlob;
    if (std.mem.eql(u8, kind, "ssh-ed25519")) {
        if ((try f.next()).len != 32) return error.BadBlob;
    } else if (std.mem.eql(u8, kind, "sk-ssh-ed25519@openssh.com")) {
        if ((try f.next()).len != 32) return error.BadBlob;
        try application(&f);
    } else if (std.mem.eql(u8, kind, "sk-ecdsa-sha2-nistp256@openssh.com")) {
        try ecdsa(&f, "nistp256");
        try application(&f);
    } else if (std.mem.startsWith(u8, kind, "ecdsa-sha2-")) {
        try ecdsa(&f, kind["ecdsa-sha2-".len..]);
    } else {
        const e = try f.next();
        if (e.len == 0 or e.len > 8) return error.BadBlob;
        if (rsaBits(try f.next()) < 2048) return error.WeakRsa;
    }
    if (f.rest.len != 0) return error.BadBlob;
}

/// The curve's name, then an uncompressed point of its size.
pub fn ecdsa(f: *Fields, curve: []const u8) KeyError!void {
    if (!std.mem.eql(u8, try f.next(), curve)) return error.BadBlob;
    const want: usize = if (std.mem.eql(u8, curve, "nistp256"))
        65
    else if (std.mem.eql(u8, curve, "nistp384"))
        97
    else
        133;
    const point = try f.next();
    if (point.len != want or point[0] != 4) return error.BadBlob;
}

/// The application of a security key, `ssh:` and what follows, as OpenSSH requires.
fn application(f: *Fields) KeyError!void {
    const app = try f.next();
    if (app.len > 256 or !std.mem.startsWith(u8, app, "ssh:")) return error.BadBlob;
    for (app) |c| if (c < 0x21 or c > 0x7e) return error.BadBlob;
}

/// Bits of an RSA modulus, an mpint that may start with zero bytes.
fn rsaBits(n: []const u8) usize {
    const i = std.mem.indexOfNone(u8, n, &.{0}) orelse return 0;
    return (n.len - i - 1) * 8 + (8 - @as(usize, @clz(n[i])));
}

/// A letter, a digit or one of `extra`.
pub fn plain(c: u8, extra: []const u8) bool {
    return std.ascii.isAlphanumeric(c) or std.mem.indexOfScalar(u8, extra, c) != null;
}

/// IN-09: a comment of at most 100 bytes of `[A-Za-z0-9@._+-]`, or none.
pub fn comment(text: []const u8) ?[]const u8 {
    if (text.len == 0 or text.len > 100) return null;
    for (text) |c| if (!plain(c, "@._+-")) return null;
    return text;
}

/// The accepted line: type, the key encoded again, the comment when kept.
pub fn writeKey(w: *Io.Writer, key: Key) Io.Writer.Error!void {
    var buf: [std.base64.standard.Encoder.calcSize(max_key_line)]u8 = undefined;
    const enc = std.base64.standard.Encoder.encode(&buf, key.blob);
    try w.print("{s} {s}", .{ key.kind, enc });
    if (key.comment) |c| try w.print(" {s}", .{c});
    try w.writeByte('\n');
}

const usage =
    \\usage: zethro-di sshkey < ANSWER
    \\       zethro-di disks
    \\       zethro-di questions SYSLOG PRODUCT-PRESEED TEST-PRESEED [custom]
    \\
;

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const io = init.io;
    var out_buf: [4096]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), io, &out_buf);
    const w = &stdout.interface;
    var err_buf: [1024]u8 = undefined;
    var stderr: Io.File.Writer = .init(.stderr(), io, &err_buf);
    const e = &stderr.interface;
    defer e.flush() catch {};
    defer w.flush() catch {};
    const argv = try init.minimal.args.toSlice(arena);
    if (argv.len == 2 and std.mem.eql(u8, argv[1], "sshkey")) return sshkey(arena, io, w, e);
    if (try disks.dispatch(arena, io, w, e, argv)) |code| return code;
    const custom = argv.len == 6 and std.mem.eql(u8, argv[5], "custom");
    if ((argv.len == 5 or custom) and std.mem.eql(u8, argv[1], "questions")) {
        const paths = [3][]const u8{
            args.path(argv[2]) catch return usageError(e),
            args.path(argv[3]) catch return usageError(e),
            args.path(argv[4]) catch return usageError(e),
        };
        return question_audit.questions(arena, io, w, paths, custom) catch |err| {
            try e.print("zethro-di: questions: {t}\n", .{err});
            return 1;
        };
    }
    return usageError(e);
}

fn usageError(e: *Io.Writer) !u8 {
    try e.writeAll(usage);
    return 2;
}

/// IN-09: the answer on standard input, the accepted line on standard output.
pub fn sshkey(arena: std.mem.Allocator, io: Io, w: *Io.Writer, e: *Io.Writer) !u8 {
    var in_buf: [4096]u8 = undefined;
    var stdin: Io.File.Reader = .init(.stdin(), io, &in_buf);
    const input = stdin.interface.allocRemaining(arena, .limited(max_key_line + 1)) catch |err| {
        try e.print("zethro-di: sshkey: {t}\n", .{err});
        return 1;
    };
    const out = try arena.alloc(u8, max_key_line);
    const key = parseKey(out, input) catch |err| {
        try e.print("zethro-di: sshkey: refused: {t}\n", .{err});
        return 1;
    };
    try writeKey(w, key);
    return 0;
}

test {
    _ = @import("installer_test.zig");
    _ = question_audit;
}
