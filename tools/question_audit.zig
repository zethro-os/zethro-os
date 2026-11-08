// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The question audit of 03-installer IN-10, split from `installer.zig` in D10.20: each question
//! the frontend was given at high or critical priority with the source of its answer, the
//! syslog written back without the debconf protocol.
//!
//! Invariants: the syslog is replaced by rename after the whole new text is written (SC-09),
//! and no protocol line is written anywhere, since the protocol carries the installer's
//! answers (ST-06).

const std = @import("std");
const Io = std.Io;
const plain = @import("installer.zig").plain;

const max_syslog = 64 * 1024 * 1024;
const max_preseed = 1024 * 1024;

/// Where the answer of an audited question comes from (IN-10).
pub const Source = union(enum) {
    product,
    /// A question of 03-installer sec. 2, 1 to 6.
    question: u8,
    testing,
    none,
};

pub const Asked = struct {
    priority: []const u8,
    name: []const u8,
    source: Source,
};

/// The debconf names of the six questions of 03-installer sec. 2, with the errors that
/// follow a wrong answer; a name ending in `/` stands for every question under it.
pub const six = [_]struct { u8, []const u8 }{
    .{ 1, "localechooser/languagelist" },
    .{ 1, "localechooser/shortlist" },
    .{ 1, "localechooser/continentlist" },
    .{ 1, "localechooser/countrylist/" },
    .{ 1, "time/zone" },
    .{ 2, "keyboard-configuration/xkb-keymap" },
    .{ 3, "passwd/user-fullname" },
    .{ 3, "passwd/username" },
    .{ 3, "passwd/username-bad" },
    .{ 3, "passwd/username-reserved" },
    .{ 3, "passwd/user-password" },
    .{ 3, "passwd/user-password-again" },
    .{ 3, "passwd/user-password-mismatch" },
    .{ 3, "passwd/user-password-empty" },
    .{ 3, "passwd/password-empty" },
    .{ 3, "passwd/password-mismatch" },
    .{ 4, "zethro/encrypt" },
    .{ 4, "partman-crypto/passphrase" },
    .{ 4, "partman-crypto/passphrase-again" },
    .{ 4, "partman-crypto/passphrase-mismatch" },
    .{ 4, "partman-crypto/passphrase-empty" },
    .{ 4, "partman-crypto/weak_passphrase" },
    .{ 5, "zethro/disk" },
    .{ 5, "zethro/no-disk" },
    .{ 6, "zethro/ssh-key" },
    .{ 6, "zethro/ssh-key-invalid" },
};

/// The question of 03-installer sec. 2 that `name` belongs to, or null. A name ending in
/// `/` in the table stands for every question under it.
pub fn sixQuestion(name: []const u8) ?u8 {
    for (six) |q| {
        const prefix = std.mem.endsWith(u8, q[1], "/");
        if (prefix and name.len > q[1].len and std.mem.startsWith(u8, name, q[1])) return q[0];
        if (!prefix and std.mem.eql(u8, name, q[1])) return q[0];
    }
    return null;
}

/// The question names a preseed file sets, its second field on each line; the lines that
/// continue a value after a trailing backslash are skipped.
pub fn preseedNames(
    arena: std.mem.Allocator,
    text: []const u8,
) !std.StringHashMapUnmanaged(void) {
    var names: std.StringHashMapUnmanaged(void) = .empty;
    var continued = false;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, " \t\r");
        const was_continued = continued;
        continued = std.mem.endsWith(u8, line, "\\");
        if (was_continued) continue;
        const t = std.mem.trimStart(u8, line, " \t");
        if (t.len == 0 or t[0] == '#') continue;
        var words = std.mem.tokenizeAny(u8, t, " \t");
        _ = words.next();
        const name = words.next() orelse continue;
        try names.put(arena, name, {});
    }
    return names;
}

const input_mark = "debconf: --> INPUT ";

/// A debconf name as the installer writes them; anything else is reported as unreadable.
fn validQuestion(name: []const u8) bool {
    if (name.len == 0 or name.len > 128) return false;
    for (name) |c| if (!plain(c, "/_.+-")) return false;
    return true;
}

/// IN-18: the questions that stand for question 5 in a custom partitioning entry, partman's,
/// the summary and the main menu its `Go Back` leaves to (H-40), GRUB's failure after a layout
/// without an EFI system partition and the menu's failure screen (H-43); in a plain entry,
/// where partman asks nothing, they have no source.
fn partitioner(name: []const u8) bool {
    return std.mem.startsWith(u8, name, "partman") or
        std.mem.eql(u8, name, "zethro/custom-summary") or
        std.mem.eql(u8, name, "grub-installer/grub-install-failed") or
        std.mem.startsWith(u8, name, "debian-installer/main-menu");
}

/// Each question the syslog shows given to the frontend at high or critical priority, once,
/// in the order first given, with the source of its answer; `custom` for a custom
/// partitioning entry.
pub fn audit(
    arena: std.mem.Allocator,
    syslog: []const u8,
    product: *const std.StringHashMapUnmanaged(void),
    testing_names: *const std.StringHashMapUnmanaged(void),
    custom: bool,
) ![]const Asked {
    var asked: std.ArrayList(Asked) = .empty;
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    var it = std.mem.splitScalar(u8, syslog, '\n');
    while (it.next()) |line| {
        const at = std.mem.indexOf(u8, line, input_mark) orelse continue;
        var words = std.mem.tokenizeScalar(u8, line[at + input_mark.len ..], ' ');
        const priority = words.next() orelse continue;
        const high = std.mem.eql(u8, priority, "high");
        if (!high and !std.mem.eql(u8, priority, "critical")) continue;
        const given = words.next() orelse "";
        const name = if (validQuestion(given)) given else "(unreadable)";
        if (seen.contains(name)) continue;
        try seen.put(arena, name, {});
        const source: Source = if (product.contains(name))
            .product
        else if (sixQuestion(name)) |q|
            .{ .question = q }
        else if (custom and partitioner(name))
            .{ .question = 5 }
        else if (testing_names.contains(name))
            .testing
        else
            .none;
        try asked.append(arena, .{
            .priority = if (high) "high" else "critical",
            .name = name,
            .source = source,
        });
    }
    return asked.items;
}

/// A line of the debconf protocol, which carries the installer's answers.
pub fn protocol(line: []const u8) bool {
    return std.mem.indexOf(u8, line, "debconf: --> ") != null or
        std.mem.indexOf(u8, line, "debconf: <-- ") != null;
}

/// Writes `syslog` without the lines of the debconf protocol.
pub fn scrub(w: *Io.Writer, syslog: []const u8) Io.Writer.Error!void {
    var it = std.mem.splitScalar(u8, syslog, '\n');
    while (it.next()) |line| {
        if (line.len == 0 and it.peek() == null) break;
        if (protocol(line)) continue;
        try w.writeAll(line);
        try w.writeByte('\n');
    }
}

/// The report of `audit` on the console, one line per question and a summary. Returns
/// false when a question has no source.
pub fn report(w: *Io.Writer, asked: []const Asked) Io.Writer.Error!bool {
    var n: [4]usize = @splat(0);
    for (asked) |a| {
        try w.print("zethro-di: question {s} {s}: ", .{ a.priority, a.name });
        switch (a.source) {
            .product => try w.writeAll("product\n"),
            .question => |q| try w.print("question {d}\n", .{q}),
            .testing => try w.writeAll("test\n"),
            .none => try w.writeAll("none\n"),
        }
        n[@backingInt(a.source)] += 1;
    }
    try w.print(
        "zethro-di: questions: {d} high or critical: {d} product, {d} of the six, " ++
            "{d} test, {d} none\n",
        .{ asked.len, n[0], n[1], n[2], n[3] },
    );
    return n[3] == 0;
}

/// IN-10: the audit on the console, the syslog written back without the protocol.
pub fn questions(
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    paths: [3][]const u8,
    custom: bool,
) !u8 {
    const cwd = Io.Dir.cwd();
    const syslog = try cwd.readFileAlloc(io, paths[0], arena, .limited(max_syslog));
    const limit: Io.Limit = .limited(max_preseed);
    const product = try preseedNames(arena, try cwd.readFileAlloc(io, paths[1], arena, limit));
    const test_names = try preseedNames(arena, try cwd.readFileAlloc(io, paths[2], arena, limit));
    const asked = try audit(arena, syslog, &product, &test_names, custom);
    const clean = try report(w, asked);
    var text: Io.Writer.Allocating = .init(arena);
    try scrub(&text.writer, syslog);
    const tmp = try std.fmt.allocPrint(arena, "{s}.zethro-new", .{paths[0]});
    try cwd.writeFile(io, .{ .sub_path = tmp, .data = text.written() });
    try Io.Dir.rename(cwd, tmp, cwd, paths[0], io);
    return if (clean) 0 else 1;
}

test "audit: partman stands for question 5 in a custom entry alone (IN-18)" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const syslog =
        \\debconf: --> INPUT critical partman-auto/automatically_partition
        \\debconf: --> INPUT high zethro/custom-summary
        \\debconf: --> INPUT high debian-installer/main-menu
        \\debconf: --> INPUT critical grub-installer/grub-install-failed
        \\debconf: --> INPUT critical debian-installer/main-menu/item-failure
        \\debconf: --> INPUT high mystery/question
        \\
    ;
    const none: std.StringHashMapUnmanaged(void) = .empty;
    const custom = try audit(a, syslog, &none, &none, true);
    try std.testing.expectEqual(Source{ .question = 5 }, custom[0].source);
    try std.testing.expectEqual(Source{ .question = 5 }, custom[1].source);
    try std.testing.expectEqual(Source{ .question = 5 }, custom[2].source);
    // H-43: GRUB's failure after a layout without an EFI system partition, and its menu's.
    try std.testing.expectEqual(Source{ .question = 5 }, custom[3].source);
    try std.testing.expectEqual(Source{ .question = 5 }, custom[4].source);
    try std.testing.expectEqual(Source.none, custom[5].source);
    const strict = try audit(a, syslog, &none, &none, false);
    try std.testing.expectEqual(Source.none, strict[0].source);
    try std.testing.expectEqual(Source.none, strict[1].source);
}
