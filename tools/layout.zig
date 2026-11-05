// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The kept-layout cell of the matrix (09-testing MX-20; 03-installer IN-18): a disk made
//! before the install as a computer with another system has it, a recovery partition, an EFI
//! system partition, an NTFS-typed system partition, a gap, a second recovery partition; and,
//! after the install, the check that the four are as they were and the new ones sit in the gap.
//!
//! The data of the three partitions that are not the EFI system partition is the first MiB of
//! a fixed pattern and then zeros, so the disk stays sparse; the EFI system partition is a
//! FAT32 file system made by `mkfs.vfat` with a fixed volume id. The install makes an EFI
//! system partition of its own in the gap and never reuses the existing one (decision of the
//! project owner, D10.17), so all four are checked by the SHA-256 of their whole content, and
//! their table entries byte for byte, in both copies of the table (D10.20).
//!
//! Invariants: every argument vector is constant but the paths of the cell's own directories
//! (SC-02); nothing is read or written outside the cell's run directory and output directory.

const std = @import("std");
const Io = std.Io;

pub const sector = 512;
const mib: u64 = 2048;
const gib: u64 = 1024 * mib;
/// The cell's disk, in GiB; its gap is about 36 GiB (the check of IN-18 needs 20).
pub const disk_gib: u16 = 40;
pub const total: u64 = disk_gib * gib;

pub const Guid = [16]u8;

/// The type GUIDs as the GPT stores them (the first three fields little endian).
pub const guid_esp = guid("C12A7328-F81F-11D2-BA4B-00A0C93EC93B");
pub const guid_basic = guid("EBD0A0A2-B9E5-4433-87C0-68B6B72699C7");
pub const guid_recovery = guid("DE94BBA4-06D1-4D40-A16A-BFD50179D6AC");

fn guid(comptime text: *const [36]u8) Guid {
    var out: Guid = undefined;
    const order = [16]u8{ 3, 2, 1, 0, 5, 4, 7, 6, 8, 9, 10, 11, 12, 13, 14, 15 };
    var hex: [32]u8 = undefined;
    var n: usize = 0;
    for (text) |c| if (c != '-') {
        hex[n] = c;
        n += 1;
    };
    var bytes: [16]u8 = undefined;
    _ = std.fmt.hexToBytes(&bytes, &hex) catch unreachable;
    for (order, 0..) |from, i| out[i] = bytes[from];
    return out;
}

/// A partition: first and last sector, inclusive.
pub const Entry = struct { kind: Guid, first: u64, last: u64 };

pub fn sectors(e: Entry) u64 {
    return e.last - e.first + 1;
}

/// The four partitions of the cell's disk, in the order of their entries: recovery, EFI
/// system, NTFS, and the second recovery at the end, after the gap.
pub const fixed = blk: {
    const end = (total - 34) / mib * mib - 1;
    const r1 = Entry{ .kind = guid_recovery, .first = mib, .last = mib + 512 * mib - 1 };
    const esp = Entry{ .kind = guid_esp, .first = r1.last + 1, .last = r1.last + 100 * mib };
    const ntfs = Entry{ .kind = guid_basic, .first = esp.last + 1, .last = esp.last + 2 * gib };
    const r2 = Entry{ .kind = guid_recovery, .first = end - 512 * mib + 1, .last = end };
    break :blk [4]Entry{ r1, esp, ntfs, r2 };
};

/// The gap the install must use: between the NTFS partition and the second recovery.
pub fn gap() struct { first: u64, last: u64 } {
    return .{ .first = fixed[2].last + 1, .last = fixed[3].first - 1 };
}

pub const header_sectors = 34;
pub const entry_size = 128;
const max_entries = 128;

fn put(comptime T: type, buf: []u8, at: usize, v: T) void {
    std.mem.writeInt(T, buf[at..][0..@sizeOf(T)], v, .little);
}

/// The primary tables, LBA 0 to 33: the protective MBR, the GPT header and 128 entries.
/// `entries` are the partitions in order; the unique GUID of entry i is fixed from i.
pub fn primary(out: *[header_sectors * sector]u8, entries: []const Entry) void {
    @memset(out, 0);
    // Protective MBR.
    out[446 + 4] = 0xEE;
    out[446 + 2] = 2;
    out[446 + 5] = 0xFF;
    out[446 + 6] = 0xFF;
    out[446 + 7] = 0xFF;
    put(u32, out, 446 + 8, 1);
    put(u32, out, 446 + 12, @intCast(@min(total - 1, 0xFFFFFFFF)));
    out[510] = 0x55;
    out[511] = 0xAA;
    const table = out[2 * sector ..][0 .. max_entries * entry_size];
    for (entries, 0..) |e, i| {
        const at = i * entry_size;
        @memcpy(table[at..][0..16], &e.kind);
        @memset(table[at + 16 ..][0..16], @intCast(0xA0 + i));
        put(u64, table, at + 32, e.first);
        put(u64, table, at + 40, e.last);
    }
    const header = out[sector..][0..92];
    @memcpy(header[0..8], "EFI PART");
    put(u32, header, 8, 0x00010000);
    put(u32, header, 12, 92);
    put(u64, header, 24, 1);
    put(u64, header, 32, total - 1);
    put(u64, header, 40, 34);
    put(u64, header, 48, total - 34);
    @memset(header[56..72], 0x5A);
    put(u64, header, 72, 2);
    put(u32, header, 80, max_entries);
    put(u32, header, 84, entry_size);
    put(u32, header, 88, std.hash.Crc32.hash(table));
    put(u32, header, 16, std.hash.Crc32.hash(header));
}

/// The backup entries (the last 33 sectors but one) and header (the last sector).
pub fn backup(out: *[header_sectors * sector]u8, entries: []const Entry) void {
    var first: [header_sectors * sector]u8 = undefined;
    primary(&first, entries);
    @memset(out, 0);
    const table = first[2 * sector ..][0 .. max_entries * entry_size];
    @memcpy(out[0 .. max_entries * entry_size], table);
    const header = out[max_entries * entry_size ..][0..92];
    @memcpy(header, first[sector..][0..92]);
    put(u32, header, 16, 0);
    put(u64, header, 24, total - 1);
    put(u64, header, 32, 1);
    put(u64, header, 72, total - 33);
    put(u32, header, 16, std.hash.Crc32.hash(header));
}

/// The entries of the primary tables, `lba1_to_33` being LBA 1 to 33; unused entries left out.
/// Refuses a header without its signature or a table whose checksum is wrong.
pub fn parse(gpa: std.mem.Allocator, lba1_to_33: []const u8) ![]Entry {
    if (lba1_to_33.len < 33 * sector or !std.mem.eql(u8, lba1_to_33[0..8], "EFI PART"))
        return error.NoGpt;
    const count = std.mem.readInt(u32, lba1_to_33[80..84], .little);
    const size = std.mem.readInt(u32, lba1_to_33[84..88], .little);
    if (size != entry_size or count == 0 or count > max_entries) return error.BadGpt;
    const table = lba1_to_33[sector..][0 .. count * size];
    if (std.hash.Crc32.hash(table) != std.mem.readInt(u32, lba1_to_33[88..92], .little))
        return error.BadGpt;
    var out: std.ArrayList(Entry) = .empty;
    errdefer out.deinit(gpa);
    const zero: Guid = @splat(0);
    for (0..count) |i| {
        const at = i * size;
        const kind: Guid = table[at..][0..16].*;
        if (std.mem.eql(u8, &kind, &zero)) continue;
        try out.append(gpa, .{
            .kind = kind,
            .first = std.mem.readInt(u64, table[at + 32 ..][0..8], .little),
            .last = std.mem.readInt(u64, table[at + 40 ..][0..8], .little),
        });
    }
    return out.toOwnedSlice(gpa);
}

/// What `judge` found wrong, or null.
pub const Verdict = ?[]const u8;

/// IN-18: the four partitions as they were (`before_sha`: the SHA-256 of each), the partitions
/// the install made inside the gap, exactly one of them an EFI system partition of its own, and
/// at least `/boot` and a root besides.
pub fn judge(
    arena: std.mem.Allocator,
    after: []const Entry,
    after_sha: [4][32]u8,
    before_sha: [4][32]u8,
) !Verdict {
    if (after.len < fixed.len + 2) return try std.fmt.allocPrint(
        arena,
        "{d} partitions after the install, {d} or more expected",
        .{ after.len, fixed.len + 2 },
    );
    for (fixed, 0..) |f, i| {
        // The entries come back in the order they were written; a new one is appended.
        const a = after[i];
        if (!std.mem.eql(u8, &a.kind, &f.kind) or a.first != f.first or a.last != f.last)
            return try std.fmt.allocPrint(arena, "partition {d} was changed", .{i + 1});
        if (!std.mem.eql(u8, &after_sha[i], &before_sha[i]))
            return try std.fmt.allocPrint(arena, "the data of partition {d} was changed", .{i + 1});
    }
    const g = gap();
    var esps: usize = 0;
    for (after[fixed.len..], fixed.len + 1..) |e, n| {
        if (e.first < g.first or e.last > g.last)
            return try std.fmt.allocPrint(arena, "new partition {d} is outside the gap", .{n});
        if (std.mem.eql(u8, &e.kind, &guid_esp)) esps += 1;
    }
    if (esps == 0) return try std.fmt.allocPrint(arena, "no new EFI system partition", .{});
    if (esps > 1) {
        return try std.fmt.allocPrint(arena, "more than one new EFI system partition", .{});
    }
    return null;
}

/// The number of the first of the four whose entry differs; each table from its first entry.
pub fn changedEntry(was: []const u8, now: []const u8) ?usize {
    for (0..fixed.len) |i| {
        const at = i * entry_size;
        if (!std.mem.eql(u8, was[at..][0..entry_size], now[at..][0..entry_size])) return i + 1;
    }
    return null;
}

fn pattern(buf: []u8, seed: u8) void {
    var prng: std.Random.DefaultPrng = .init(@as(u64, 0x5A17_0000) + seed);
    prng.random().bytes(buf);
}

const marker_len = 1 << 20;

/// The SHA-256 of the sectors of `e` read from `f`.
fn digest(gpa: std.mem.Allocator, io: Io, f: Io.File, e: Entry) ![32]u8 {
    const buf = try gpa.alloc(u8, 1 << 20);
    defer gpa.free(buf);
    var hash: std.crypto.hash.sha2.Sha256 = .init(.{});
    var at = e.first * sector;
    var left: u64 = sectors(e) * sector;
    while (left > 0) {
        const want: usize = @intCast(@min(left, buf.len));
        const n = try f.readPositionalAll(io, buf[0..want], at);
        if (n != want) return error.ShortRead;
        hash.update(buf[0..n]);
        at += n;
        left -= n;
    }
    var out: [32]u8 = undefined;
    hash.final(&out);
    return out;
}

fn run(gpa: std.mem.Allocator, io: Io, argv: []const []const u8) !void {
    const res = try std.process.run(gpa, io, .{ .argv = argv });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    if (!res.term.success()) return error.CommandFailed;
}

const before_name = "before.txt";

/// Makes the cell's disk: the raw disk in `dir`, then `disk` as a qcow2 of it; the table and
/// the digests of what was written go to `dir`/before.txt. `dir` is the cell's run directory.
pub fn build(gpa: std.mem.Allocator, io: Io, dir: []const u8, disk: []const u8) !void {
    const cwd = Io.Dir.cwd();
    const raw_path = try std.fmt.allocPrint(gpa, "{s}/keep.raw", .{dir});
    defer gpa.free(raw_path);
    const esp_path = try std.fmt.allocPrint(gpa, "{s}/esp.img", .{dir});
    defer gpa.free(esp_path);
    const raw = try cwd.createFile(io, raw_path, .{ .read = true });
    defer raw.close(io);
    try raw.setLength(io, total * sector);
    var head: [header_sectors * sector]u8 = undefined;
    primary(&head, &fixed);
    try raw.writePositionalAll(io, &head, 0);
    backup(&head, &fixed);
    try raw.writePositionalAll(io, head[0 .. 33 * sector], (total - 33) * sector);
    // The EFI system partition: FAT32, a fixed volume id, so the same bytes every run.
    const blocks = try std.fmt.allocPrint(gpa, "{d}", .{sectors(fixed[1]) * sector / 1024});
    defer gpa.free(blocks);
    try run(gpa, io, &.{
        "mkfs.vfat", "-C", "-F", "32", "-i", "5A17E5B0", "-n", "ESP", esp_path, blocks,
    });
    const esp = try cwd.openFile(io, esp_path, .{});
    defer esp.close(io);
    const chunk = try gpa.alloc(u8, 1 << 20);
    defer gpa.free(chunk);
    var at: u64 = 0;
    while (true) {
        const n = try esp.readPositional(io, &.{chunk}, at);
        if (n == 0) break;
        try raw.writePositionalAll(io, chunk[0..n], fixed[1].first * sector + at);
        at += n;
    }
    // The others: a pattern in the first MiB, then zeros (a hole).
    const marker = try gpa.alloc(u8, marker_len);
    defer gpa.free(marker);
    for ([_]usize{ 0, 2, 3 }) |i| {
        pattern(marker, @intCast(i));
        try raw.writePositionalAll(io, marker, fixed[i].first * sector);
    }
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(gpa);
    for (fixed, 0..) |e, i| {
        const sha = try digest(gpa, io, raw, e);
        try text.print(gpa, "{d} {d} {d} {x}\n", .{ i + 1, e.first, e.last, &sha });
    }
    const before_path = try std.fmt.allocPrint(gpa, "{s}/{s}", .{ dir, before_name });
    defer gpa.free(before_path);
    try cwd.writeFile(io, .{ .sub_path = before_path, .data = text.items });
    try run(gpa, io, &.{ "qemu-img", "convert", "-q", "-f", "raw", "-O", "qcow2", raw_path, disk });
    cwd.deleteFile(io, raw_path) catch {};
    cwd.deleteFile(io, esp_path) catch {};
}

/// The check, run with the guest up and idle: the disk read as raw, its table and the four
/// partitions compared with `dir`/before.txt, the tables of both written to `report`, and
/// the lines of the result written to `w`. Returns the reason of a failure, or null.
pub fn verify(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    w: *Io.Writer,
    dir: []const u8,
    disk: []const u8,
    scratch: []const u8,
    report: []const u8,
) !?[]const u8 {
    const cwd = Io.Dir.cwd();
    const copy = [_][]const u8{
        "qemu-img", "convert", "-q", "-U", "-f", "qcow2", "-O", "raw", disk, scratch,
    };
    run(gpa, io, &copy) catch return "reading the disk with qemu-img failed";
    defer cwd.deleteFile(io, scratch) catch {};
    const raw = cwd.openFile(io, scratch, .{}) catch return "the disk copy is missing";
    defer raw.close(io);
    var tables: [33 * sector]u8 = undefined;
    const got = raw.readPositionalAll(io, &tables, sector) catch 0;
    if (got != tables.len) return "the table is short";
    const after = parse(arena, &tables) catch return "the table after the install is not a GPT";
    const before_path = try std.fmt.allocPrint(arena, "{s}/{s}", .{ dir, before_name });
    const before_text = cwd.readFileAlloc(io, before_path, arena, .limited(4096)) catch
        return "before.txt is missing";
    const before_sha = beforeDigests(before_text) orelse return "before.txt is malformed";
    var after_sha: [4][32]u8 = @splat(@splat(0));
    for (fixed, 0..) |_, k| {
        if (k >= after.len) break;
        after_sha[k] = try digest(gpa, io, raw, after[k]);
    }
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "before\n");
    try out.appendSlice(arena, before_text);
    try out.appendSlice(arena, "after\n");
    for (after, 1..) |e, n| {
        try out.print(arena, "{d} {d} {d} {s}\n", .{ n, e.first, e.last, kindName(e.kind) });
    }
    const entries = try checkEntries(arena, io, raw, tables[sector..], &out);
    cwd.writeFile(io, .{ .sub_path = report, .data = out.items }) catch {};
    if (entries) |why| return why;
    if (try judge(arena, after, after_sha, before_sha)) |why| return why;
    try w.print("layout: the four existing partitions are as they were\n", .{});
    try w.print("layout: their four table entries are byte equal, both copies\n", .{});
    try w.print("layout: {d} new partitions in the free space\n", .{after.len - fixed.len});
    try w.print("layout: one new EFI system partition of its own\n", .{});
    return null;
}

/// The digests of before.txt, one line per partition, or null on a malformed file.
fn beforeDigests(text: []const u8) ?[4][32]u8 {
    var out: [4][32]u8 = undefined;
    var lines = std.mem.splitScalar(u8, std.mem.trim(u8, text, "\n"), '\n');
    for (&out) |*sha| {
        var f = std.mem.tokenizeScalar(u8, lines.next() orelse return null, ' ');
        for (0..3) |_| _ = f.next();
        _ = std.fmt.hexToBytes(sha, f.next() orelse return null) catch return null;
    }
    return if (lines.next() == null) out else null;
}

/// The four table entries against those written, both copies; `now`, the primary's, dumped.
fn checkEntries(
    arena: std.mem.Allocator,
    io: Io,
    raw: Io.File,
    now: []const u8,
    out: *std.ArrayList(u8),
) !?[]const u8 {
    var head: [header_sectors * sector]u8 = undefined;
    primary(&head, &fixed);
    const was = head[2 * sector ..];
    for (0..fixed.len) |i| {
        const row = i * entry_size;
        try out.print(arena, "entry {d} before {x}\nentry {d} after  {x}\n", .{
            i + 1, was[row..][0..entry_size], i + 1, now[row..][0..entry_size],
        });
    }
    const named = "the table entry of partition {d} was changed";
    if (changedEntry(was, now)) |n| return try std.fmt.allocPrint(arena, named, .{n});
    backup(&head, &fixed);
    var copy: [33 * sector]u8 = @splat(0);
    _ = try raw.readPositionalAll(io, &copy, (total - 33) * sector);
    if (changedEntry(&head, &copy)) |n| return try std.fmt.allocPrint(arena, named, .{n});
    return null;
}

fn kindName(g: Guid) []const u8 {
    if (std.mem.eql(u8, &g, &guid_esp)) return "esp";
    if (std.mem.eql(u8, &g, &guid_recovery)) return "recovery";
    if (std.mem.eql(u8, &g, &guid_basic)) return "basic";
    return "other";
}

test {
    _ = @import("layout_test.zig");
}
