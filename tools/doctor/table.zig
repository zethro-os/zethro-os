// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The coverage list of 09-testing sec. 5: every requirement marked T up to the current
//! release, and how it is verified: by a check of the doctor on the running system, by the
//! matrix, or by the build. Plain data, so the lint reads it without the checks.

pub const Kind = enum { runtime, matrix, build };

pub const Entry = struct { id: []const u8, kind: Kind, note: []const u8 };

pub const entries = [_]Entry{
    .{ .id = "R-BASE-02", .kind = .runtime, .note = "every listed package installed" },
    .{ .id = "R-BASE-03", .kind = .runtime, .note = "memory, disk and idle CPU (04 sec. 4)" },
    .{ .id = "R-BASE-06", .kind = .build, .note = "this table and the coverage rule of the lint" },
    .{ .id = "R-BASE-05", .kind = .matrix, .note = "UEFI, Secure Boot, BIOS cells; the checklist" },
    .{ .id = "R-INST-02", .kind = .runtime, .note = "stage files and SSH" },
    .{ .id = "R-INST-03", .kind = .runtime, .note = "the marker of a passed stage 2" },
    .{ .id = "R-INST-04", .kind = .matrix, .note = "a stock Debian cell, nightly (D08.1)" },
    .{ .id = "R-INST-01", .kind = .matrix, .note = "the question audit of every cell (MX-05)" },
    .{ .id = "R-INST-05", .kind = .runtime, .note = "/ on LUKS2, or a plain disk" },
    .{
        .id = "R-DESK-06",
        .kind = .runtime,
        .note = "the boot skins; the installer's by screenshots",
    },
    .{ .id = "R-TOOL-01", .kind = .runtime, .note = "zsh, its configuration, Starship" },
    .{ .id = "R-TOOL-02", .kind = .runtime, .note = "each tool of 05 sec. 3, its settings" },
    .{ .id = "R-TOOL-03", .kind = .runtime, .note = "zig version equals the pin, /opt/zig" },
    .{ .id = "R-TOOL-04", .kind = .runtime, .note = "the examples built and run (DV-01)" },
    .{ .id = "R-TOOL-05", .kind = .runtime, .note = "man -w and the help option (DV-03)" },
    .{ .id = "R-NET-01", .kind = .runtime, .note = "the netplan file and its renderer" },
    .{ .id = "R-NET-02", .kind = .runtime, .note = "each tool of 06-network sec. 4" },
    .{ .id = "R-NET-03", .kind = .runtime, .note = "netplan generate (NP-03)" },
    .{ .id = "R-NET-04", .kind = .runtime, .note = "sshd's effective configuration" },
    .{ .id = "R-NET-05", .kind = .runtime, .note = "timesyncd, resolved, the stub link" },
    .{ .id = "R-SEC-01", .kind = .runtime, .note = "the loaded ruleset equals the managed one" },
    .{ .id = "R-SEC-02", .kind = .runtime, .note = "AppArmor enforced, none in complain" },
    .{ .id = "R-SEC-03", .kind = .runtime, .note = "zethro-update the only updater (UP-01)" },
    .{ .id = "R-SEC-04", .kind = .runtime, .note = "07 sec. 4 read back on the system" },
    .{ .id = "R-SEC-05", .kind = .runtime, .note = "listening sockets" },
    .{ .id = "R-PIPE-01", .kind = .build, .note = "zig build image" },
    .{ .id = "R-PIPE-03", .kind = .matrix, .note = "the quick and the full matrix" },
    .{ .id = "R-PIPE-02", .kind = .build, .note = "two product images compared (RP-05, PB-01)" },
    .{ .id = "R-PIPE-04", .kind = .runtime, .note = "zethro-keyring, its key and source" },
    .{ .id = "R-PIPE-05", .kind = .matrix, .note = "the update cell (D07.2)" },
    .{ .id = "R-SEC-08", .kind = .runtime, .note = "every apt source signed (RP-02)" },
    .{ .id = "R-PIPE-08", .kind = .build, .note = "zig build image, timed in the evidence" },
    .{ .id = "R-SEC-10", .kind = .runtime, .note = "the options of /etc/zethro/options (HD-04)" },
    .{ .id = "R-SEC-11", .kind = .runtime, .note = "prlimit in a login's PAM session (HD-19)" },
    .{ .id = "R-SEC-12", .kind = .runtime, .note = "printing off, or cupsd enforced (HD-21)" },
    .{ .id = "R-RT-01", .kind = .runtime, .note = "what the Core needs of the system" },
};
