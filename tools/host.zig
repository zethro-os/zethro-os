// SPDX-License-Identifier: BSD-2-Clause
//! What the matrix runner reads about the machine it runs on (09-testing sec. 3): whether a
//! directory is on a tmpfs, so a cell's throwaway disk never lands on a durable file system,
//! and how many huge pages are free for guest memory.
//!
//! Invariants: the functions read text the kernel wrote (`/proc/self/mountinfo`,
//! `/proc/meminfo`) and never fail on a line they do not understand: such a line counts as
//! absent, so the answer errs towards no tmpfs and no huge pages.

const std = @import("std");

/// The file system type of the mount holding the absolute path `path`, from the text of
/// `/proc/self/mountinfo`: the longest mount point that is `path` or a directory above it.
pub fn fsTypeOf(mountinfo: []const u8, path: []const u8) ?[]const u8 {
    _ = mountinfo;
    _ = path;
    return null;
}

/// Free huge pages in KiB, from the text of `/proc/meminfo`: `HugePages_Free` times
/// `Hugepagesize`; 0 when either is missing.
pub fn hugepagesFreeKib(meminfo: []const u8) u64 {
    _ = meminfo;
    return 1;
}

const testing = std.testing;

const sample_mountinfo =
    \\29 1 259:4 / / rw,relatime shared:1 - ext4 /dev/nvme0n1p4 rw,errors=remount-ro
    \\49 29 0:42 / /tmp rw,nosuid,nodev shared:85 - tmpfs tmpfs rw,size=16299140k
    \\111 29 259:2 / /store rw,noatime shared:148 - ext4 /dev/nvme0n1p2 rw
    \\120 111 0:50 / /store/zethro/cache/run rw,relatime shared:150 - tmpfs tmpfs rw,size=24g
    \\121 29 0:51 / /store2 rw - tmpfs tmpfs rw
    \\
;

test "fsTypeOf: the longest mount point above the path, by whole components" {
    try testing.expectEqualStrings("tmpfs", fsTypeOf(sample_mountinfo, "/store/zethro/cache/run").?);
    try testing.expectEqualStrings("tmpfs", fsTypeOf(sample_mountinfo, "/store/zethro/cache/run/a").?);
    try testing.expectEqualStrings("ext4", fsTypeOf(sample_mountinfo, "/store/zethro/cache").?);
    try testing.expectEqualStrings("ext4", fsTypeOf(sample_mountinfo, "/store/zethro/cache/runner").?);
    // /store2 is not below /store.
    try testing.expectEqualStrings("ext4", fsTypeOf(sample_mountinfo, "/store/x").?);
    try testing.expectEqualStrings("tmpfs", fsTypeOf(sample_mountinfo, "/store2/x").?);
    try testing.expectEqualStrings("tmpfs", fsTypeOf(sample_mountinfo, "/tmp").?);
    try testing.expectEqualStrings("ext4", fsTypeOf(sample_mountinfo, "/").?);
}

test "fsTypeOf: a relative path or text without mounts has no answer" {
    try testing.expect(fsTypeOf(sample_mountinfo, "store/zethro") == null);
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
