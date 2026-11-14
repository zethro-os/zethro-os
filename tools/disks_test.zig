// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `disks.zig` (03-installer IN-17): the storage units of question 5, their
//! model, bus and size, and the installation medium left out.

const std = @import("std");
const disks = @import("disks.zig");

const testing = std.testing;

test "unitName: whole units of NVMe, SCSI and SATA, virtio and MMC; nothing else" {
    for ([_][]const u8{ "nvme0n1", "nvme1n2", "sda", "sdab", "vda", "mmcblk0" }) |n|
        try testing.expect(disks.unitName(n));
    const others = [_][]const u8{
        "sr0",          "loop0",       "ram0",      "dm-0", "md0", "zram0",
        "mmcblk0boot0", "mmcblk0rpmb", "nvme0n1p1", "sda1", "",    "sd",
        "nvme0",        "vda1",        "mmcblk",    "sdA",
    };
    for (others) |n| try testing.expect(!disks.unitName(n));
}

test "unitOf: the unit of a device, itself or a partition" {
    const cases = [_][2][]const u8{
        .{ "/dev/sdb1", "sdb" },          .{ "/dev/sdb", "sdb" },
        .{ "/dev/nvme0n1p2", "nvme0n1" }, .{ "/dev/nvme0n1", "nvme0n1" },
        .{ "/dev/mmcblk0p1", "mmcblk0" }, .{ "/dev/sr0", "sr0" },
        .{ "/dev/vda3", "vda" },
    };
    for (cases) |c| try testing.expectEqualStrings(c[1], disks.unitOf(c[0]));
}

test "mediumUnit: the unit whose device is the source of /cdrom" {
    const usb = "rootfs / rootfs rw 0 0\n/dev/sdb1 /cdrom iso9660 ro,relatime 0 0\n" ++
        "none /proc proc rw 0 0\n";
    try testing.expectEqualStrings("sdb", disks.mediumUnit(usb).?);
    const whole = "/dev/sdc /cdrom iso9660 ro 0 0\n";
    try testing.expectEqualStrings("sdc", disks.mediumUnit(whole).?);
    try testing.expectEqualStrings("sr0", disks.mediumUnit("/dev/sr0 /cdrom iso9660 ro 0 0\n").?);
    try testing.expect(disks.mediumUnit("/dev/sda1 /target ext4 rw 0 0\n") == null);
    try testing.expect(disks.mediumUnit("") == null);
    // A mount below /cdrom is not the medium's.
    try testing.expect(disks.mediumUnit("/dev/sdd1 /cdrom/x vfat rw 0 0\n") == null);
}

test "busOf: NVMe, USB or SATA by the device path, SCSI, virtio, MMC" {
    const p = "../devices/pci0000:00/0000:00:14.0/";
    try testing.expectEqual(disks.Bus.nvme, disks.busOf("nvme0n1", p ++ "nvme/nvme0/nvme0n1"));
    try testing.expectEqual(disks.Bus.usb, disks.busOf("sdb", p ++ "usb2/2-1/2-1:1.0/host6/" ++
        "target6:0:0/6:0:0:0/block/sdb"));
    try testing.expectEqual(disks.Bus.sata, disks.busOf("sda", p ++ "ata1/host0/target0:0:0/" ++
        "0:0:0:0/block/sda"));
    try testing.expectEqual(disks.Bus.scsi, disks.busOf("sdc", p ++ "host2/block/sdc"));
    try testing.expectEqual(disks.Bus.virtio, disks.busOf("vda", p ++ "virtio1/block/vda"));
    try testing.expectEqual(disks.Bus.mmc, disks.busOf("mmcblk0", p ++ "mmc0/block/mmcblk0"));
    try testing.expectEqualStrings("NVMe", disks.Bus.nvme.label());
    try testing.expectEqualStrings("USB", disks.Bus.usb.label());
}

test "sizeText: GB of 10^9 bytes with one decimal" {
    var buf: [32]u8 = undefined;
    try testing.expectEqualStrings("1000.2 GB", disks.sizeText(&buf, 1_000_204_886_016));
    try testing.expectEqualStrings("32.0 GB", disks.sizeText(&buf, 32_017_047_552));
    try testing.expectEqualStrings("0.5 GB", disks.sizeText(&buf, 512_110_190_592 / 1000));
    const tib: u64 = 1024 * 1024 * 1024 * 1024;
    try testing.expectEqualStrings("8796.1 GB", disks.sizeText(&buf, 8 * tib));
}

test "model: trimmed, by allow-list, never empty (SC-01)" {
    var buf: [disks.max_model]u8 = undefined;
    const ssd = "Samsung SSD 980 1TB";
    try testing.expectEqualStrings(ssd, disks.model(&buf, ssd ++ "  \n"));
    try testing.expectEqualStrings("Ultra Fit", disks.model(&buf, "  Ultra Fit\n"));
    // A comma, a backslash or a dollar would break the debconf choices.
    try testing.expectEqualStrings("a_b_c_d", disks.model(&buf, "a,b\\c$d"));
    try testing.expectEqualStrings("unknown model", disks.model(&buf, " \n"));
    const long: [200]u8 = @splat('x');
    try testing.expectEqual(disks.max_model, disks.model(&buf, &long).len);
}

fn file(dir: std.Io.Dir, path: []const u8, data: []const u8) !void {
    const io = testing.io;
    if (std.fs.path.dirname(path)) |d| try dir.createDirPath(io, d);
    try dir.writeFile(io, .{ .sub_path = path, .data = data });
}

/// A unit below `devices/<rel>` and its link in `block/`.
const Fake = struct {
    name: []const u8,
    rel: []const u8,
    sectors: []const u8,
    ro: []const u8 = "0\n",
    model: ?[]const u8,
};

fn unit(sys: std.Io.Dir, u: Fake) !void {
    const name = u.name;
    const rel = u.rel;
    const sectors = u.sectors;
    const ro = u.ro;
    const mdl = u.model;
    const io = testing.io;
    var buf: [512]u8 = undefined;
    const at = try std.fmt.bufPrint(&buf, "devices/{s}/block/{s}", .{ rel, name });
    try sys.createDirPath(io, at);
    var p: [600]u8 = undefined;
    try file(sys, try std.fmt.bufPrint(&p, "{s}/size", .{at}), sectors);
    try file(sys, try std.fmt.bufPrint(&p, "{s}/ro", .{at}), ro);
    if (mdl) |m| try file(sys, try std.fmt.bufPrint(&p, "{s}/device/model", .{at}), m);
    var t: [600]u8 = undefined;
    const target = try std.fmt.bufPrint(&t, "../{s}", .{at});
    try sys.symLink(io, target, try std.fmt.bufPrint(&p, "block/{s}", .{name}), .{});
}

test "list: the units sorted by name, the medium, read-only and empty units left out" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "block");
    const pci = "pci0000:00/0000:00:1f.2";
    try unit(tmp.dir, .{
        .name = "sda",
        .rel = pci ++ "/ata1/host0/target0:0:0/0:0:0:0",
        .sectors = "1953525168\n",
        .ro = "0\n",
        .model = "WDC WD10EZEX\n",
    });
    try unit(tmp.dir, .{
        .name = "nvme0n1",
        .rel = pci ++ "/nvme/nvme0",
        .sectors = "1953525168\n",
        .ro = "0\n",
        .model = null,
    });
    const nvme_model = "devices/" ++ pci ++ "/nvme/nvme0/block/nvme0n1/device/model";
    try file(tmp.dir, nvme_model, "Samsung SSD 980 1TB\n");
    try unit(tmp.dir, .{
        .name = "sdb",
        .rel = pci ++ "/usb2/2-1/host6/target6:0:0/6:0:0:0",
        .sectors = "62533296\n",
        .ro = "0\n",
        .model = "Ultra Fit\n",
    });
    try unit(tmp.dir, .{
        .name = "sdc",
        .rel = pci ++ "/usb2/2-2/host7/target7:0:0/7:0:0:0",
        .sectors = "0\n",
        .ro = "0\n",
        .model = "Card\n",
    });
    try unit(tmp.dir, .{
        .name = "sdd",
        .rel = pci ++ "/ata2/host1/target1:0:0/1:0:0:0",
        .sectors = "1000\n",
        .ro = "1\n",
        .model = "RO\n",
    });
    try unit(tmp.dir, .{
        .name = "sr0",
        .rel = pci ++ "/ata3/host2/target2:0:0/2:0:0:0",
        .sectors = "2097152\n",
        .ro = "0\n",
        .model = "DVD\n",
    });
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const mounts = "/dev/sdb1 /cdrom iso9660 ro 0 0\n";
    const units = try disks.list(a.allocator(), io, tmp.dir, mounts);
    try testing.expectEqual(@as(usize, 2), units.len);
    try testing.expectEqualStrings("nvme0n1", units[0].name);
    try testing.expectEqual(disks.Bus.nvme, units[0].bus);
    try testing.expectEqualStrings("Samsung SSD 980 1TB", units[0].model);
    try testing.expectEqual(@as(u64, 1953525168 * 512), units[0].bytes);
    try testing.expectEqualStrings("sda", units[1].name);
    try testing.expectEqual(disks.Bus.sata, units[1].bus);
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try disks.writeChoices(&out.writer, units);
    try testing.expectEqualStrings(
        "/dev/nvme0n1, /dev/sda\n" ++
            "nvme0n1: Samsung SSD 980 1TB\\, NVMe\\, 1000.2 GB, " ++
            "sda: WDC WD10EZEX\\, SATA\\, 1000.2 GB\n",
        out.written(),
    );
}

test "list: no unit at all is an empty list, and its choices are two empty lines" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "block");
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const units = try disks.list(a.allocator(), io, tmp.dir, "");
    try testing.expectEqual(@as(usize, 0), units.len);
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try disks.writeChoices(&out.writer, units);
    try testing.expectEqualStrings("\n\n", out.written());
}

test "command: without /proc/mounts the medium cannot be told, so no unit is offered" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "sys/block");
    var sys = try tmp.dir.openDir(io, "sys", .{});
    defer sys.close(io);
    const ata = "pci0000:00/0000:00:1f.2/ata1/host0/target0:0:0/0:0:0:0";
    try unit(sys, .{ .name = "sda", .rel = ata, .sectors = "1953525168\n", .model = null });
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    var out: std.Io.Writer.Allocating = .init(a.allocator());
    var err: std.Io.Writer.Allocating = .init(a.allocator());
    const refused = try disks.command(a.allocator(), io, tmp.dir, &out.writer, &err.writer);
    try testing.expectEqual(@as(u8, 1), refused);
    try testing.expectEqualStrings("", out.written());
    try testing.expect(std.mem.indexOf(u8, err.written(), "/proc/mounts") != null);
    try tmp.dir.createDirPath(io, "proc");
    try file(tmp.dir, "proc/mounts", "");
    const listed = try disks.command(a.allocator(), io, tmp.dir, &out.writer, &err.writer);
    try testing.expectEqual(@as(u8, 0), listed);
    try testing.expect(std.mem.startsWith(u8, out.written(), "/dev/sda\n"));
}
