// SPDX-License-Identifier: BSD-2-Clause
//! The text of the files the image builder adds to the base image (03-installer sec. 1 and
//! 2): the package selection, the preseed of each edition, the boot menus of GRUB (UEFI) and
//! isolinux (BIOS), the sources file of the installed system, and the pending list.
//!
//! Every value written here passed an allow-list before (package names by `pkglist.zig`, base
//! fields by `base.zig`); the fixed text is the chapter's. Test-only content (IN-06) is written
//! only when the caller passes a test overlay.

const std = @import("std");
const Io = std.Io;
const pkglist = @import("pkglist.zig");
const base = @import("base.zig");

pub const Edition = pkglist.Edition;

/// What stage 1 installs and what it leaves to the `apt` step of stage 2 (IN-02).
pub const Selection = struct {
    install: []const []const u8,
    pending: []const []const u8,

    pub fn deinit(s: Selection, gpa: std.mem.Allocator) void {
        _ = s;
        _ = gpa;
    }
};

/// Package name of a pool path such as `/pool/main/c/curl/curl_8.14.1-2_amd64.deb`, or null
/// when the path is not a valid `.deb` name.
pub fn poolName(path: []const u8) ?[]const u8 {
    _ = path;
    return null;
}

/// Splits the edition's packages into those the image holds and the rest. Packages this
/// repository builds (`zethro-*`, 01-overview sec. 5) are in neither: they arrive with their
/// increments. Names borrow from `lists`.
pub fn select(
    gpa: std.mem.Allocator,
    lists: []const pkglist.List,
    pool: *const std.StringHashMapUnmanaged(void),
) !Selection {
    _ = gpa;
    _ = lists;
    _ = pool;
    return error.OutOfMemory;
}

/// One edition's preseed: the shared file, then the package include and the late command;
/// with `test_overlay`, the overlay and the test key installation follow (IN-06).
pub fn preseed(
    w: *Io.Writer,
    common: []const u8,
    edition: Edition,
    install: []const []const u8,
    test_overlay: ?[]const u8,
) !void {
    _ = w;
    _ = common;
    _ = edition;
    _ = install;
    _ = test_overlay;
}

pub const Menu = struct { edition: Edition, testing: bool };

/// `/boot/grub/grub.cfg` for UEFI boots.
pub fn grubMenu(w: *Io.Writer, menu: Menu) !void {
    _ = w;
    _ = menu;
}

/// `/isolinux/isolinux.cfg` for BIOS boots.
pub fn isolinuxMenu(w: *Io.Writer, menu: Menu) !void {
    _ = w;
    _ = menu;
}

/// The deb822 sources file of the installed system (IN-05).
pub fn sources(w: *Io.Writer, b: base.Base) !void {
    _ = w;
    _ = b;
}

/// The packages left for stage 2, one per line.
pub fn pendingList(w: *Io.Writer, pending: []const []const u8) !void {
    _ = w;
    _ = pending;
}

const testing = std.testing;

fn render(comptime f: anytype, args: anytype) ![]u8 {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    errdefer out.deinit();
    try @call(.auto, f, .{&out.writer} ++ args);
    return out.toOwnedSlice();
}

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

test "poolName reads the package name of a pool path" {
    try testing.expectEqualStrings("curl", poolName("/pool/main/c/curl/curl_8.14.1-2_amd64.deb").?);
    try testing.expectEqualStrings("g++", poolName("/pool/main/g/gcc/g++_14.2.0-19_amd64.deb").?);
    try testing.expect(poolName("/pool/main/c/curl/curl_8.14.1-2_amd64.udeb") == null);
    try testing.expect(poolName("/pool/main/c/curl/Curl;rm_1_amd64.deb") == null);
    try testing.expect(poolName("/pool/main/c/curl/README") == null);
}

test "select splits by the pool and skips this repository's packages" {
    var n: usize = 0;
    const list = try pkglist.parse(testing.allocator,
        \\curl  # R-NET-02
        \\nmap  # R-NET-02
        \\zethro-setup  # R-INST-02
    , &n);
    defer list.deinit(testing.allocator);
    var pool: std.StringHashMapUnmanaged(void) = .empty;
    defer pool.deinit(testing.allocator);
    try pool.put(testing.allocator, "curl", {});
    try pool.put(testing.allocator, "zethro-setup", {});
    const s = try select(testing.allocator, &.{list}, &pool);
    defer s.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 1), s.install.len);
    try testing.expectEqualStrings("curl", s.install[0]);
    try testing.expectEqual(@as(usize, 1), s.pending.len);
    try testing.expectEqualStrings("nmap", s.pending[0]);
}

test "preseed: shared part, package include, late command; no test content by default" {
    const p = try render(preseed, .{ "d-i passwd/root-login boolean false\n", .server, &[_][]const u8{ "curl", "nano" }, null });
    defer testing.allocator.free(p);
    try testing.expect(std.mem.startsWith(u8, p, "d-i passwd/root-login boolean false\n"));
    try testing.expect(has(p, "d-i pkgsel/include string curl nano\n"));
    try testing.expect(has(p, "d-i preseed/late_command string sh /cdrom/preseed/late.sh server\n"));
    try testing.expect(!has(p, "test_key"));
}

test "preseed with the test overlay installs the test key after late.sh" {
    const p = try render(preseed, .{ "", .desktop, &[_][]const u8{"curl"}, "d-i passwd/username string zethro\n" });
    defer testing.allocator.free(p);
    try testing.expect(has(p, "d-i passwd/username string zethro\n"));
    try testing.expect(has(p, "late_command string sh /cdrom/preseed/late.sh desktop && "));
    try testing.expect(has(p, "/cdrom/zethro/test_key.pub /target/home/zethro/.ssh/authorized_keys"));
}

test "grub menu: both editions, expert and rescue; the test entry only in test images" {
    const g = try render(grubMenu, .{Menu{ .edition = .server, .testing = false }});
    defer testing.allocator.free(g);
    try testing.expect(has(g, "menuentry 'Install Zethro OS server'"));
    try testing.expect(has(g, "menuentry 'Install Zethro OS desktop'"));
    try testing.expect(has(g, "menuentry 'Install (expert, all questions)'"));
    try testing.expect(has(g, "menuentry 'Rescue'"));
    try testing.expect(std.mem.indexOf(u8, g, "'Install Zethro OS server'").? < std.mem.indexOf(u8, g, "'Install Zethro OS desktop'").?);
    try testing.expect(has(g, "preseed/file=/cdrom/preseed/zethro-server.cfg"));
    try testing.expect(has(g, "partman-auto/expert_recipe_file=/cdrom/preseed/partman-uefi.recipe"));
    try testing.expect(!has(g, "console=ttyS0"));
    try testing.expect(!has(g, "set timeout"));
    const t = try render(grubMenu, .{Menu{ .edition = .server, .testing = true }});
    defer testing.allocator.free(t);
    try testing.expect(has(t, "set timeout=3"));
    try testing.expect(has(t, "terminal_output serial console"));
    try testing.expect(has(t, "preseed/file=/cdrom/preseed/zethro-server-test.cfg"));
    try testing.expect(has(t, "priority=critical"));
    try testing.expect(has(t, "--- console=ttyS0,115200n8"));
}

test "isolinux menu: BIOS recipe; desktop image lists desktop first" {
    const m = try render(isolinuxMenu, .{Menu{ .edition = .desktop, .testing = false }});
    defer testing.allocator.free(m);
    try testing.expect(has(m, "partman-auto/expert_recipe_file=/cdrom/preseed/partman-bios.recipe"));
    try testing.expect(std.mem.indexOf(u8, m, "Install Zethro OS desktop").? < std.mem.indexOf(u8, m, "Install Zethro OS server").?);
    try testing.expect(!has(m, "serial 0"));
    const t = try render(isolinuxMenu, .{Menu{ .edition = .desktop, .testing = true }});
    defer testing.allocator.free(t);
    try testing.expect(std.mem.startsWith(u8, t, "serial 0 115200\n"));
    try testing.expect(has(t, "timeout 30"));
    try testing.expect(has(t, "preseed/file=/cdrom/preseed/zethro-desktop-test.cfg"));
}

test "sources name the live mirror and the security origin" {
    const b: base.Base = .{
        .suite = "trixie",
        .release = "13.7",
        .components = &.{ "main", "non-free-firmware" },
        .mirror = "https://deb.debian.org/debian",
        .security_mirror = "https://security.debian.org/debian-security",
        .snapshot_mirror = "https://snapshot.debian.org/archive/debian",
        .snapshot = "20260913T000000Z",
        .image = .{ .name = "debian-13.0.0-amd64-DVD-1.iso", .sha256 = "c998fe73ca8dbce235f189a2a92873bf0a8f70b0982f361629a18a0f38b6fe92" },
    };
    const s = try render(sources, .{b});
    defer testing.allocator.free(s);
    try testing.expect(has(s, "URIs: https://deb.debian.org/debian\nSuites: trixie trixie-updates\nComponents: main non-free-firmware\n"));
    try testing.expect(has(s, "URIs: https://security.debian.org/debian-security\nSuites: trixie-security\n"));
    try testing.expect(has(s, "Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg\n"));
}

test "pending list: one name per line" {
    const p = try render(pendingList, .{&[_][]const u8{ "nmap", "tmux" }});
    defer testing.allocator.free(p);
    try testing.expect(std.mem.endsWith(u8, p, "nmap\ntmux\n"));
}
