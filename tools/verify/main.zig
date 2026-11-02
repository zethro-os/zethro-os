// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//
// zethro-verify: verify a Zethro release with the release key and nothing else.
// Detached: --key KEY.asc --sums SHA256SUMS --sig SHA256SUMS.sig [FILE...]
// Clearsigned: --key KEY.asc --inrelease InRelease
// Exit codes: 0 ok, 1 signature invalid, 2 checksum mismatch, 3 wrong key,
// 4 malformed input, 5 file not found.

const std = @import("std");
const Io = std.Io;
const base = @import("base.zig");
const load = @import("load.zig");
const check = @import("check.zig");
const clear = @import("clear.zig");
const sums = @import("sums.zig");

pub const PINNED_FP_HEX = "2E86F711F7565CB0060620968986AD054C013545";

var stdout_buf: [4096]u8 = undefined;

const Args = struct {
    key: ?[]const u8 = null,
    sig: ?[]const u8 = null,
    sums: ?[]const u8 = null,
    inrelease: ?[]const u8 = null,
    fingerprint: ?[]const u8 = null,
    files: std.ArrayList([]const u8) = .empty,
};

fn parseArgs(alloc: std.mem.Allocator, it: *std.process.Args.Iterator) Args {
    var a: Args = .{};
    while (it.next()) |arg| {
        if (std.mem.eql(u8, arg, "--key")) {
            a.key = it.next() orelse load.usage();
        } else if (std.mem.eql(u8, arg, "--sig")) {
            a.sig = it.next() orelse load.usage();
        } else if (std.mem.eql(u8, arg, "--sums")) {
            a.sums = it.next() orelse load.usage();
        } else if (std.mem.eql(u8, arg, "--inrelease")) {
            a.inrelease = it.next() orelse load.usage();
        } else if (std.mem.eql(u8, arg, "--fingerprint")) {
            a.fingerprint = it.next() orelse load.usage();
        } else if (std.mem.eql(u8, arg, "--help")) {
            load.help();
        } else if (std.mem.startsWith(u8, arg, "--")) {
            load.usage();
        } else a.files.append(alloc, arg) catch base.errExit(.malformed, "out of memory", .{});
    }
    return a;
}

pub fn main(init: std.process.Init) !void {
    base.g_io = init.io;
    const alloc = std.heap.page_allocator;
    var out_w = Io.File.stdout().writer(base.g_io, &stdout_buf);
    const out = &out_w.interface;
    var it = init.minimal.args.iterate();
    _ = it.next();
    var a = parseArgs(alloc, &it);
    defer a.files.deinit(alloc);
    const kp = a.key orelse load.usage();

    // The key is accepted only when it computes to the pinned fingerprint.
    const key = load.loadKey(alloc, kp);
    const fp_hex = std.fmt.bytesToHex(key.fp, .upper);
    const expected = a.fingerprint orelse PINNED_FP_HEX;
    if (!std.ascii.eqlIgnoreCase(&fp_hex, expected))
        base.errExit(.fp_mismatch, "key fingerprint {s} is not {s}", .{ &fp_hex, expected });

    if (a.inrelease) |ip| try clearsigned(alloc, out, key.pubkey, ip);
    try detached(alloc, out, key.pubkey, a);
}

// Clearsigned path.
fn clearsigned(alloc: std.mem.Allocator, out: *Io.Writer, pubkey: [32]u8, ip: []const u8) !void {
    const text = base.readFile(alloc, ip);
    defer alloc.free(text);
    const cs = clear.extractCleartext(alloc, text) catch
        base.errExit(.malformed, "{s}: not a clearsigned file", .{ip});
    defer alloc.free(cs.doc);
    const si = load.loadSigFromArmor(alloc, cs.sig_block, "InRelease");
    if (si.sig_type != 0x01)
        base.errExit(.malformed, "InRelease: signature type 0x{X}, expected 0x01", .{si.sig_type});
    if (!check.verifyDoc(pubkey, si, cs.doc)) {
        try out.print("FAIL {s} signature invalid\n", .{ip});
        base.exitWith(out, .sig_invalid);
    }
    try out.print("ok {s}\n", .{ip});
    base.exitWith(out, .ok);
}

// Detached path.
fn detached(alloc: std.mem.Allocator, out: *Io.Writer, pubkey: [32]u8, a: Args) !void {
    const sp = a.sig orelse load.usage();
    const spp = a.sums orelse load.usage();
    const sig_text = base.readFile(alloc, sp);
    defer alloc.free(sig_text);
    const si = load.loadSigFromArmor(alloc, sig_text, "signature");
    if (si.sig_type != 0x00)
        base.errExit(.malformed, "signature type 0x{X}, expected 0x00", .{si.sig_type});

    const sums_text = base.readFile(alloc, spp);
    defer alloc.free(sums_text);
    if (!check.verifyDoc(pubkey, si, sums_text)) {
        try out.print("FAIL {s} signature invalid\n", .{spp});
        base.exitWith(out, .sig_invalid);
    }
    try out.print("ok {s} signature\n", .{spp});

    const entries = try sums.parseSums(alloc, sums_text);
    defer alloc.free(entries);
    var mismatch = false;
    var missing = false;
    if (a.files.items.len > 0) {
        for (a.files.items) |want| {
            var found: ?sums.SumEntry = null;
            for (entries) |e| if (std.mem.eql(u8, e.name, want)) {
                found = e;
                break;
            };
            const e = found orelse {
                try out.print("FAIL {s} not in {s}\n", .{ want, spp });
                mismatch = true;
                continue;
            };
            sums.checkOne(alloc, out, e, &mismatch, &missing);
        }
    } else {
        for (entries) |e| sums.checkOne(alloc, out, e, &mismatch, &missing);
    }
    if (mismatch) base.exitWith(out, .sum_mismatch);
    if (missing) base.exitWith(out, .not_found);
    base.exitWith(out, .ok);
}

test {
    _ = @import("base.zig");
    _ = @import("armor.zig");
    _ = @import("packet.zig");
    _ = @import("check.zig");
    _ = @import("sums.zig");
    _ = @import("clear.zig");
    _ = @import("fixtures_test.zig");
}
