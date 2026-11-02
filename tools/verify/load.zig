// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! zethro-verify: the key and signature loaders, which exit on malformed input.

const std = @import("std");
const base = @import("base.zig");
const armor = @import("armor.zig");
const packet = @import("packet.zig");

/// True when `text` is ASCII armor; the release key is published in binary (D10.13).
pub fn isArmored(text: []const u8) bool {
    return std.mem.startsWith(u8, std.mem.trimStart(u8, text, " \t\r\n"), "-----BEGIN PGP");
}

fn packetOf(alloc: std.mem.Allocator, raw: []const u8, tag: u8, what: []const u8) []const u8 {
    const pkts = packet.walkPackets(alloc, raw) catch
        base.errExit(.malformed, "{s}: packet walk failed", .{what});
    defer alloc.free(pkts);
    for (pkts) |p| if (p.tag == tag) return p.body;
    base.errExit(.malformed, "{s}: no packet with tag {d}", .{ what, tag });
}

pub fn firstPacket(
    alloc: std.mem.Allocator,
    text: []const u8,
    tag: u8,
    what: []const u8,
) []const u8 {
    const a = armor.armorDecode(alloc, text) catch
        base.errExit(.malformed, "{s}: armor decode failed", .{what});
    if (!a.crc_ok) base.errExit(.malformed, "{s}: CRC24 mismatch", .{what});
    return packetOf(alloc, a.body, tag, what);
}

/// The key of an armored file or of the binary keyring `gpg --export` writes.
pub fn loadKey(alloc: std.mem.Allocator, path: []const u8) packet.KeyInfo {
    const text = base.readFile(alloc, path);
    defer alloc.free(text);
    const body = if (isArmored(text))
        firstPacket(alloc, text, 6, "key")
    else
        packetOf(alloc, text, 6, "key");
    return packet.parseKey(body) catch base.errExit(.malformed, "key: bad public-key packet", .{});
}

pub fn loadSigFromArmor(
    alloc: std.mem.Allocator,
    text: []const u8,
    what: []const u8,
) packet.SigInfo {
    return packet.parseSig(firstPacket(alloc, text, 2, what)) catch
        base.errExit(.malformed, "{s}: bad signature packet", .{what});
}

const USAGE = "usage: zethro-verify --key FILE --sums SHA256SUMS --sig SHA256SUMS.sig " ++
    "[FILE...]\n       zethro-verify --key FILE --inrelease InRelease\n" ++
    "       [--fingerprint HEX] pins another key, for test keys";

pub fn usage() noreturn {
    base.errExit(.malformed, USAGE, .{});
}

/// `--help`: the usage on standard output, exit 0 (05-shell-tools DV-03).
pub fn help() noreturn {
    var buf: [512]u8 = undefined;
    var w = std.Io.File.stdout().writer(base.g_io, &buf);
    w.interface.writeAll(USAGE ++ "\n") catch {};
    base.exitWith(&w.interface, .ok);
}
