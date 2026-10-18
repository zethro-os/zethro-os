// SPDX-License-Identifier: BSD-2-Clause
//! What the matrix runner reads about the machine it runs on (09-testing sec. 3): whether a
//! directory is on a tmpfs, so a cell's throwaway disk never lands on a durable file system,
//! and how many huge pages are free for guest memory.
//!
//! Invariants: the functions read text the kernel wrote (`/proc/self/mountinfo`,
//! `/proc/meminfo`) and never fail on a line they do not understand: such a line counts as
//! absent, so the answer errs towards no tmpfs and no huge pages.

const std = @import("std");
const Io = std.Io;
const qemu = @import("qemu.zig");

/// KVM when `/dev/kvm` opens for reading and writing; huge pages when enough are free for a
/// guest of `memory_mib`.
pub fn probe(io: Io, gpa: std.mem.Allocator, memory_mib: u32) qemu.Host {
    // An empty slice frees as nothing.
    const meminfo: []u8 = readProc(io, gpa, "/proc/meminfo") catch &.{};
    defer gpa.free(meminfo);
    return .{
        .kvm = if (Io.Dir.cwd().openFile(io, "/dev/kvm", .{ .mode = .read_write })) |f| blk: {
            f.close(io);
            break :blk true;
        } else |_| false,
        .hugepages = hugepagesFreeKib(meminfo) >= @as(u64, memory_mib) * 1024,
    };
}

/// Whether the absolute path `path` is on a tmpfs, by `/proc/self/mountinfo`.
pub fn onTmpfs(io: Io, gpa: std.mem.Allocator, path: []const u8) !bool {
    const text = try readProc(io, gpa, "/proc/self/mountinfo");
    defer gpa.free(text);
    const fstype = fsTypeOf(text, path) orelse return false;
    return std.mem.eql(u8, fstype, "tmpfs");
}

/// A `/proc` file read to its end: its size reads as 0, so a read sized by `stat` gets
/// nothing.
fn readProc(io: Io, gpa: std.mem.Allocator, path: []const u8) ![]u8 {
    const file = try Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    var buf: [4096]u8 = undefined;
    var reader = file.readerStreaming(io, &buf);
    return reader.interface.allocRemaining(gpa, .limited(1 << 20));
}

/// The file system type of the mount holding the absolute path `path`, from the text of
/// `/proc/self/mountinfo`: the longest mount point that is `path` or a directory above it.
pub fn fsTypeOf(mountinfo: []const u8, path: []const u8) ?[]const u8 {
    if (path.len == 0 or path[0] != '/') return null;
    var best: ?[]const u8 = null;
    var best_len: usize = 0;
    var lines = std.mem.splitScalar(u8, mountinfo, '\n');
    while (lines.next()) |line| {
        // ID PARENT MAJ:MIN ROOT MOUNT_POINT OPTIONS [OPTIONAL...] - FSTYPE SOURCE SUPER
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        for (0..4) |_| _ = fields.next() orelse break;
        const point = fields.next() orelse continue;
        const dash = std.mem.indexOf(u8, line, " - ") orelse continue;
        var after = std.mem.tokenizeScalar(u8, line[dash + 3 ..], ' ');
        const fstype = after.next() orelse continue;
        if (!below(path, point) or point.len < best_len) continue;
        best, best_len = .{ fstype, point.len };
    }
    return best;
}

/// Whether `path` is the mount point `point` or lies under it, by whole components.
fn below(path: []const u8, point: []const u8) bool {
    if (std.mem.eql(u8, point, "/")) return true;
    if (!std.mem.startsWith(u8, path, point)) return false;
    return path.len == point.len or path[point.len] == '/';
}

/// Free huge pages in KiB, from the text of `/proc/meminfo`: `HugePages_Free` times
/// `Hugepagesize`; 0 when either is missing.
pub fn hugepagesFreeKib(meminfo: []const u8) u64 {
    const free = field(meminfo, "HugePages_Free:") orelse return 0;
    const size = field(meminfo, "Hugepagesize:") orelse return 0;
    return std.math.mul(u64, free, size) catch 0;
}

/// The first number after `name` at the start of a line, or null.
fn field(text: []const u8, name: []const u8) ?u64 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, name)) continue;
        var it = std.mem.tokenizeScalar(u8, line[name.len..], ' ');
        return std.fmt.parseInt(u64, it.next() orelse return null, 10) catch null;
    }
    return null;
}

const testing = std.testing;

const mounts =
    \\29 1 259:4 / / rw,relatime shared:1 - ext4 /dev/nvme0n1p4 rw,errors=remount-ro
    \\49 29 0:42 / /tmp rw,nosuid,nodev shared:85 - tmpfs tmpfs rw,size=16299140k
    \\111 29 259:2 / /store rw,noatime shared:148 - ext4 /dev/nvme0n1p2 rw
    \\120 111 0:50 / /store/zethro/cache/run rw,relatime shared:150 - tmpfs tmpfs rw,size=24g
    \\121 29 0:51 / /store2 rw - tmpfs tmpfs rw
    \\
;

test "fsTypeOf: the longest mount point above the path, by whole components" {
    try testing.expectEqualStrings("tmpfs", fsTypeOf(mounts, "/store/zethro/cache/run").?);
    try testing.expectEqualStrings("tmpfs", fsTypeOf(mounts, "/store/zethro/cache/run/a").?);
    try testing.expectEqualStrings("ext4", fsTypeOf(mounts, "/store/zethro/cache").?);
    try testing.expectEqualStrings("ext4", fsTypeOf(mounts, "/store/zethro/cache/runner").?);
    // /store2 is not below /store.
    try testing.expectEqualStrings("ext4", fsTypeOf(mounts, "/store/x").?);
    try testing.expectEqualStrings("tmpfs", fsTypeOf(mounts, "/store2/x").?);
    try testing.expectEqualStrings("tmpfs", fsTypeOf(mounts, "/tmp").?);
    try testing.expectEqualStrings("ext4", fsTypeOf(mounts, "/").?);
}

test "fsTypeOf: a relative path or text without mounts has no answer" {
    try testing.expect(fsTypeOf(mounts, "store/zethro") == null);
    try testing.expect(fsTypeOf("", "/tmp") == null);
    try testing.expect(fsTypeOf("49 29 0:42 / /tmp rw\n", "/tmp") == null);
}

test "hugepagesFreeKib: free pages times their size" {
    const meminfo =
        \\MemTotal:       32599716 kB
        \\HugePages_Total:    4096
        \\HugePages_Free:     4000
        \\HugePages_Rsvd:        0
        \\Hugepagesize:       2048 kB
        \\
    ;
    try testing.expectEqual(@as(u64, 4000 * 2048), hugepagesFreeKib(meminfo));
    const size = "Hugepagesize: 2048 kB\n";
    try testing.expectEqual(@as(u64, 0), hugepagesFreeKib("HugePages_Free: 0\n" ++ size));
    try testing.expectEqual(@as(u64, 0), hugepagesFreeKib(size));
    try testing.expectEqual(@as(u64, 0), hugepagesFreeKib("HugePages_Free: x\n" ++ size));
}
