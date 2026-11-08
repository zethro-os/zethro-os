// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The cells of the QEMU matrix (09-testing sec. 2, MX-11 to MX-13): the full matrix of the
//! nightly run, the quick matrix of `zig build check`, the screenshot and options cells, and
//! the nine variants of the test images. Plain data, built at compile time, so `build.zig`,
//! the runner and the lint read the same list.

const std = @import("std");

pub const Firmware = enum { uefi, bios };
pub const Edition = enum { server, desktop };
/// MX-11: a fresh install, from the previous release (MX-12), the update cell (MX-10), a
/// screenshot cell (MX-16), the options cell (MX-17), a keep, hand or back cell (MX-20), or a
/// language cell (MX-21).
pub const Path = enum {
    fresh,
    previous,
    update,
    screens,
    custom,
    options,
    keep,
    hand,
    back,
    language,
};

pub const max_name = 64;

/// MX-07: at most this many cells run at once.
pub const at_once = 4;

/// R-BASE-03's disk limit of each edition, a bound on a cell's disk on the run tmpfs (MX-07);
/// a unit test holds it to the doctor's.
pub const disk_limit_mib: std.EnumArray(Edition, u64) = .init(.{ .server = 2560, .desktop = 6144 });

/// MX-07: what a cell's step claims of the build's memory: its guest's memory, its disk's
/// bound on the tmpfs and the emulator's own.
pub fn claimMib(c: Cell) u64 {
    return @as(u64, c.memoryMib()) + disk_limit_mib.get(c.edition) + 1024;
}

pub const Cell = struct {
    firmware: Firmware,
    edition: Edition,
    memory_gib: u8,
    encrypted: bool,
    static: bool,
    path: Path,

    /// MX-11: `<firmware>-<edition>-<memory>-<encrypted or plain>-<dhcp or static>-<path>`.
    pub fn name(c: Cell, buf: *[max_name]u8) []const u8 {
        const v = Image.variantOf(c.encrypted, c.static, false);
        return std.fmt.bufPrint(buf, "{t}-{t}-{d}g-{s}-{t}", .{
            c.firmware, c.edition, c.memory_gib, v, c.path,
        }) catch unreachable;
    }

    /// MX-13: the test image's variant, `<encrypted or plain>-<dhcp or static>`, with
    /// `-options` for the options cell (MX-17).
    pub fn variant(c: Cell) []const u8 {
        return Image.variantOf(c.encrypted, c.static, c.path == .options);
    }

    pub fn memoryMib(c: Cell) u32 {
        return @as(u32, c.memory_gib) * 1024;
    }
};

/// MX-13: one test image per edition, encryption and network; MX-17: the ninth, the plain
/// DHCP server's with the security options.
pub const Image = struct {
    edition: Edition,
    encrypted: bool,
    static: bool,
    options: bool = false,

    pub fn variant(i: Image) []const u8 {
        return variantOf(i.encrypted, i.static, i.options);
    }

    fn variantOf(encrypted: bool, static: bool, options_: bool) []const u8 {
        if (options_) return "plain-dhcp-options";
        if (encrypted) return if (static) "encrypted-static" else "encrypted-dhcp";
        return if (static) "plain-static" else "plain-dhcp";
    }
};

pub const images = blk: {
    var out: [9]Image = undefined;
    var n = 0;
    for ([_]Edition{ .server, .desktop }) |e| for ([_]bool{ true, false }) |enc| {
        for ([_]bool{ false, true }) |st| {
            out[n] = .{ .edition = e, .encrypted = enc, .static = st };
            n += 1;
        }
    };
    out[n] = .{ .edition = .server, .encrypted = false, .static = false, .options = true };
    break :blk out;
};

/// 09-testing sec. 2: every fresh combination but a desktop at 2 GiB, then the cells of the
/// previous release's two test images, the encrypted DHCP server and the plain static desktop.
pub const full = blk: {
    var out: [30]Cell = undefined;
    var n = 0;
    for ([_]Firmware{ .uefi, .bios }) |fw| for ([_]Edition{ .server, .desktop }) |e| {
        const memories: []const u8 = if (e == .server) &.{ 2, 8 } else &.{8};
        for (memories) |m| for ([_]bool{ true, false }) |enc| for ([_]bool{ false, true }) |st| {
            out[n] = .{
                .firmware = fw,
                .edition = e,
                .memory_gib = m,
                .encrypted = enc,
                .static = st,
                .path = .fresh,
            };
            n += 1;
        };
    };
    for ([_]Firmware{ .uefi, .bios }) |fw| {
        for ([_]u8{ 2, 8 }) |m| {
            out[n] = .{
                .firmware = fw,
                .edition = .server,
                .memory_gib = m,
                .encrypted = true,
                .static = false,
                .path = .previous,
            };
            n += 1;
        }
        out[n] = .{
            .firmware = fw,
            .edition = .desktop,
            .memory_gib = 8,
            .encrypted = false,
            .static = true,
            .path = .previous,
        };
        n += 1;
    }
    if (n != out.len) @compileError("the full matrix is not 30 cells");
    break :blk out;
};

/// 09-testing sec. 2: the quick matrix of `zig build check`: two fresh cells, from D10.10 the
/// four entries' screens (MX-16), its update cell last (MX-10).
pub const quick = [_]Cell{
    .{
        .firmware = .uefi,
        .edition = .server,
        .memory_gib = 2,
        .encrypted = true,
        .static = false,
        .path = .fresh,
    },
    .{
        .firmware = .bios,
        .edition = .desktop,
        .memory_gib = 8,
        .encrypted = false,
        .static = true,
        .path = .fresh,
    },
    screens[0],
    screens[2],
    custom[0],
    custom[1],
    keep[0],
    .{
        .firmware = .uefi,
        .edition = .server,
        .memory_gib = 2,
        .encrypted = true,
        .static = false,
        .path = .update,
    },
};

/// MX-16, D10.10: the custom cells, the plain DHCP images of both editions on UEFI, each with
/// its entry's partition menu.
pub const custom = [_]Cell{
    .{
        .firmware = .uefi,
        .edition = .server,
        .memory_gib = 2,
        .encrypted = false,
        .static = false,
        .path = .custom,
    },
    .{
        .firmware = .uefi,
        .edition = .desktop,
        .memory_gib = 8,
        .encrypted = false,
        .static = false,
        .path = .custom,
    },
};

/// MX-16: the screenshot cells of the nightly run, which the 30 do not count; the plain DHCP
/// server test image on each firmware and, from D10.1, the desktop's on UEFI.
pub const screens = blk: {
    var out: [3]Cell = undefined;
    for ([_]Firmware{ .uefi, .bios }, 0..) |fw, i| out[i] = .{
        .firmware = fw,
        .edition = .server,
        .memory_gib = 2,
        .encrypted = false,
        .static = false,
        .path = .screens,
    };
    out[2] = .{
        .firmware = .uefi,
        .edition = .desktop,
        .memory_gib = 8,
        .encrypted = false,
        .static = false,
        .path = .screens,
    };
    break :blk out;
};

/// MX-17: the options cell, the ninth test image's.
pub const options = [_]Cell{.{
    .firmware = .uefi,
    .edition = .server,
    .memory_gib = 8,
    .encrypted = false,
    .static = false,
    .path = .options,
}};

/// MX-20, D10.17: the server at 2 GiB on UEFI, the custom partitioning entry installed onto
/// a disk with other systems on it, the cell driving the partitioner: the keep cells, its
/// guided recipe on the encrypted DHCP image (the layout of H-31) and the plain one, and the
/// hand cell of D10.20, the same layout made by hand on the encrypted image, and the back cell
/// of H-43, the partitioner entered again after the base system.
pub const keep = [_]Cell{
    .{
        .firmware = .uefi,
        .edition = .server,
        .memory_gib = 2,
        .encrypted = true,
        .static = false,
        .path = .keep,
    },
    .{
        .firmware = .uefi,
        .edition = .server,
        .memory_gib = 2,
        .encrypted = false,
        .static = false,
        .path = .keep,
    },
    .{
        .firmware = .uefi,
        .edition = .server,
        .memory_gib = 2,
        .encrypted = true,
        .static = false,
        .path = .hand,
    },
    .{
        .firmware = .uefi,
        .edition = .server,
        .memory_gib = 2,
        .encrypted = true,
        .static = false,
        .path = .back,
    },
};

/// MX-21, D10.18: the language cells, the plain DHCP image of each edition on UEFI, its language
/// and country asked on the graphical screens and the install followed to the doctor.
pub const language = [_]Cell{
    .{
        .firmware = .uefi,
        .edition = .server,
        .memory_gib = 2,
        .encrypted = false,
        .static = false,
        .path = .language,
    },
    .{
        .firmware = .uefi,
        .edition = .desktop,
        .memory_gib = 8,
        .encrypted = false,
        .static = false,
        .path = .language,
    },
};

/// MX-15: the cells of the nightly run and its report, the 30, the screenshot cells, the
/// options cell, the keep and the language cells.
pub const nightly = full ++ screens ++ custom ++ options ++ keep ++ language;

/// Every cell with an expectation file: the full, the quick, the screenshot and the options
/// cells; the quick matrix's fresh cells are also in the full one, so a name may come twice.
pub const all = full ++ quick ++ screens ++ custom ++ options ++ keep ++ language;

/// The loopback port of a cell's SSH: one per cell, so cells at once never share one.
pub fn port(index: usize) u16 {
    return @intCast(10022 + index);
}

test {
    _ = @import("cells_test.zig");
    _ = @import("upgrade_test.zig");
}
