// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `zethro-doctor --reboot-notice` (07-security sec. 3, R-SEC-03): the line the top bar's
//! generic monitor shows, the same sentence and test as the shell's login notice
//! (`conf/shell/zethro-40-login.zsh`): a newer kernel than the running one is in `/boot`.
//! Prints nothing otherwise. Reads `/boot` and the running release; needs no privilege.

const std = @import("std");
const Io = std.Io;

/// The release of the newest `vmlinuz-<release>` among `names`, in the numeric order zsh's
/// `(n)` glob qualifier uses; null when there is none.
pub fn newest(names: []const []const u8) ?[]const u8 {
    var best: ?[]const u8 = null;
    for (names) |n| {
        if (!std.mem.startsWith(u8, n, "vmlinuz-")) continue;
        const release = n["vmlinuz-".len..];
        if (best == null or naturalLess(best.?, release)) best = release;
    }
    return best;
}

/// Digit runs compared as numbers, everything else byte by byte.
fn naturalLess(a: []const u8, b: []const u8) bool {
    var i: usize = 0;
    var j: usize = 0;
    while (i < a.len and j < b.len) {
        if (std.ascii.isDigit(a[i]) and std.ascii.isDigit(b[j])) {
            const ie = std.mem.indexOfNonePos(u8, a, i, "0123456789") orelse a.len;
            const je = std.mem.indexOfNonePos(u8, b, j, "0123456789") orelse b.len;
            const x = std.mem.trimStart(u8, a[i..ie], "0");
            const y = std.mem.trimStart(u8, b[j..je], "0");
            if (x.len != y.len) return x.len < y.len;
            switch (std.mem.order(u8, x, y)) {
                .lt => return true,
                .gt => return false,
                .eq => {},
            }
            i = ie;
            j = je;
        } else {
            if (a[i] != b[j]) return a[i] < b[j];
            i += 1;
            j += 1;
        }
    }
    return a.len - i < b.len - j;
}

/// Writes the notice when `/boot` holds a newer kernel than `running`.
pub fn write(
    arena: std.mem.Allocator,
    io: Io,
    boot: Io.Dir,
    running: []const u8,
    w: *Io.Writer,
) !void {
    var names: std.ArrayList([]const u8) = .empty;
    var it = boot.iterate();
    while (try it.next(io)) |e| {
        if (e.kind == .file) try names.append(arena, try arena.dupe(u8, e.name));
    }
    const release = newest(names.items) orelse return;
    if (std.mem.eql(u8, release, running)) return;
    // The release came from a file name in /boot: printable bytes only reach the panel.
    for (release) |b| if (b < 0x21 or b > 0x7e) return;
    try w.print("zethro: kernel {s} is installed; reboot to use it.\n", .{release});
}

const testing = std.testing;

test "newest: numeric order, as zsh's (n) qualifier" {
    const names = [_][]const u8{
        "config-6.12.38+deb13-amd64",  "vmlinuz-6.12.9+deb13-amd64",
        "vmlinuz-6.12.38+deb13-amd64", "vmlinuz-6.12.10+deb13-amd64",
    };
    try testing.expectEqualStrings("6.12.38+deb13-amd64", newest(&names).?);
    try testing.expect(newest(&.{"initrd.img-6.12.38+deb13-amd64"}) == null);
}

test "write: a line only when a newer kernel than the running one is installed" {
    var tmp = testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "vmlinuz-6.12.38+deb13-amd64", .data = "" });
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    var out: Io.Writer.Allocating = .init(a.allocator());
    try write(a.allocator(), testing.io, tmp.dir, "6.12.38+deb13-amd64", &out.writer);
    try testing.expectEqualStrings("", out.written());
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "vmlinuz-6.12.41+deb13-amd64", .data = "" });
    try write(a.allocator(), testing.io, tmp.dir, "6.12.38+deb13-amd64", &out.writer);
    try testing.expectEqualStrings(
        "zethro: kernel 6.12.41+deb13-amd64 is installed; reboot to use it.\n",
        out.written(),
    );
}
