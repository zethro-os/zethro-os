// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `release request` and `release adopt` (08-pipeline RL-11, RL-12): the signing request
//! in the handover, and the project owner's two signatures checked and taken in.
//!
//! Invariants: the build user never reads the signer's keyring and removes none of the
//! signer's files; each signature file is read once, into the work directory, and the copy
//! checked is the copy installed; gpg and gpgv by argument vector, with the staged public
//! half alone as the keyring (SC-05, SC-07); a refusal changes nothing in the staged release.

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const sha256 = @import("sha256.zig");
const point_run = @import("point_run.zig");
const sign = @import("sign.zig");
const stage = @import("stage.zig");

const Ctx = point_run.Ctx;

const release_rel = "repo/dists/zethro/Release";

fn sumsRel(c: Ctx, version: []const u8) ![]const u8 {
    return std.fmt.allocPrint(c.arena, "repo/images/{s}/SHA256SUMS", .{version});
}

fn keyRel(c: Ctx, version: []const u8) ![]const u8 {
    return std.fmt.allocPrint(c.arena, "repo/images/{s}/{s}", .{ version, stage.public_name });
}

const ReqOpts = struct {
    root: []const u8,
    stage: []const u8,
    handover: []const u8,
    version: []const u8,
    pin: []const u8,
};

/// RL-11: `<handover>/<version>/request/` replaced, `signed/` created empty.
fn request(c: Ctx, o: ReqOpts) !void {
    const dir = try c.path(o.handover, o.version);
    const signed = try c.path(dir, "signed");
    const cwd = Io.Dir.cwd();
    try cwd.createDirPath(c.io, signed);
    var top = try cwd.openDir(c.io, dir, .{});
    defer top.close(c.io);
    {
        var s = try top.openDir(c.io, "signed", .{ .iterate = true });
        defer s.close(c.io);
        var it = s.iterate();
        if (try it.next(c.io) != null) {
            try c.w.print("release: {s} holds files; the signer removes them first\n", .{signed});
            return error.SignedNotEmpty;
        }
    }
    try top.setFilePermissions(c.io, "signed", .fromMode(0o2770), .{});
    try top.deleteTree(c.io, "request");
    try top.createDirPath(c.io, "request");
    var req = try top.openDir(c.io, "request", .{});
    defer req.close(c.io);
    var st = try cwd.openDir(c.io, o.stage, .{});
    defer st.close(c.io);
    try Io.Dir.copyFile(st, release_rel, req, "Release", c.io, .{});
    try Io.Dir.copyFile(st, try sumsRel(c, o.version), req, "SHA256SUMS", c.io, .{});
    const head = try c.run(&.{ "git", "-C", o.root, "rev-parse", "HEAD" });
    var text: Io.Writer.Allocating = .init(c.arena);
    try sign.request(&text.writer, .{
        .version = o.version,
        .commit = std.mem.trimEnd(u8, head, "\n"),
        .fingerprint = o.pin,
        .release_sha256 = try sha256.file(c.gpa, c.io, req, "Release"),
        .sums_sha256 = try sha256.file(c.gpa, c.io, req, "SHA256SUMS"),
        .dir = dir,
    });
    try req.writeFile(c.io, .{ .sub_path = "REQUEST", .data = text.written() });
    for ([_][]const u8{ "Release", "SHA256SUMS", "REQUEST" }) |n|
        try req.setFilePermissions(c.io, n, .fromMode(0o640), .{});
    try top.setFilePermissions(c.io, "request", .fromMode(0o2750), .{});
    var buf: [4200]u8 = undefined;
    try c.w.writeAll(try sign.builtLine(&buf, o.version, signed));
}

const AdoptOpts = struct {
    stage: []const u8,
    signed: []const u8,
    version: []const u8,
    pin: []const u8,
    work: []const u8,
};

/// RL-12: the signed directory's two files, read once into `work`.
fn takeSigned(c: Ctx, o: AdoptOpts, work: Io.Dir) ![]const u8 {
    var sd = try Io.Dir.cwd().openDir(c.io, o.signed, .{ .iterate = true });
    defer sd.close(c.io);
    var names: std.ArrayList([]const u8) = .empty;
    var it = sd.iterate();
    while (try it.next(c.io)) |e| {
        if (e.kind != .file) {
            try c.w.print("release-adopt: {s} is not a regular file\n", .{e.name});
            return error.NotAFile;
        }
        try names.append(c.arena, try c.arena.dupe(u8, e.name));
    }
    sign.signedSet(names.items) catch |err| {
        try c.w.print("release-adopt: {s} must hold exactly InRelease and SHA256SUMS.sig\n", .{
            o.signed,
        });
        return err;
    };
    var inrelease: []const u8 = "";
    for (sign.signed_names) |n| {
        const data = sd.readFileAlloc(c.io, n, c.arena, .limited(sign.max_signed)) catch |err| {
            try c.w.print("release-adopt: {s}: {t}\n", .{ n, err });
            return err;
        };
        try work.writeFile(c.io, .{ .sub_path = n, .data = data });
        if (std.mem.eql(u8, n, "InRelease")) inrelease = data;
    }
    return inrelease;
}

/// RL-12: gpgv with the staged public half alone; its verdict as `sign.status` reads it.
fn verified(
    c: Ctx,
    o: AdoptOpts,
    home: []const u8,
    what: []const u8,
    argv: []const []const u8,
) !void {
    const keyring = try c.path(o.stage, try keyRel(c, o.version));
    const head = [_][]const u8{
        "gpgv", "--homedir", home, "--status-fd", "1", "--keyring", keyring,
    };
    const all = try std.mem.concat(c.arena, []const u8, &.{ &head, argv });
    const out = try c.run(all);
    sign.status(out, o.pin) catch |err| {
        try c.w.print("release-adopt: {s}: {t}\n", .{ what, err });
        return err;
    };
}

fn adopt(c: Ctx, o: AdoptOpts) !void {
    const cwd = Io.Dir.cwd();
    try cwd.deleteTree(c.io, o.work);
    const home = try c.path(o.work, "gnupg");
    try cwd.createDirPath(c.io, home);
    try cwd.setFilePermissions(c.io, home, .fromMode(0o700), .{});
    var work = try cwd.openDir(c.io, o.work, .{});
    defer work.close(c.io);
    const inrelease = try takeSigned(c, o, work);
    sign.clearSigned(inrelease) catch |err| {
        try c.w.writeAll("release-adopt: InRelease is not one clear-signed message, SHA-512\n");
        return err;
    };
    const keyring = try c.path(o.stage, try keyRel(c, o.version));
    const colons = try c.run(&.{
        "gpg",           "--homedir",   home,    "--batch", "--no-autostart",
        "--with-colons", "--show-keys", keyring,
    });
    if (!std.mem.eql(u8, try sign.publicFingerprint(colons), o.pin)) {
        try c.w.print("release-adopt: the staged key is not {s}\n", .{o.pin});
        return error.WrongKey;
    }
    const text = try c.path(o.work, "Release");
    const in_path = try c.path(o.work, "InRelease");
    try verified(c, o, home, "InRelease", &.{ "--output", text, in_path });
    const max = 1 << 20;
    const got = try cwd.readFileAlloc(c.io, text, c.arena, .limited(max));
    var st = try cwd.openDir(c.io, o.stage, .{});
    defer st.close(c.io);
    if (!std.mem.eql(u8, got, try st.readFileAlloc(c.io, release_rel, c.arena, .limited(max)))) {
        try c.w.writeAll("release-adopt: InRelease signs another Release than the staged one\n");
        return error.NotTheRelease;
    }
    const sums = try c.path(o.stage, try sumsRel(c, o.version));
    try verified(c, o, home, "SHA256SUMS.sig", &.{ try c.path(o.work, "SHA256SUMS.sig"), sums });
    // D10.14: the published verifier is one more file of the signed sums.
    try stage.checkStagedVerifier(c, o.stage, o.version);
    try Io.Dir.copyFile(work, "InRelease", st, "repo/dists/zethro/InRelease", c.io, .{});
    const sig = try std.fmt.allocPrint(c.arena, "{s}.sig", .{try sumsRel(c, o.version)});
    try Io.Dir.copyFile(work, "SHA256SUMS.sig", st, sig, c.io, .{});
    try stage.manifest(c, o.stage);
    var buf: [128]u8 = undefined;
    try c.w.writeAll(try stage.doneLine(&buf, o.version, o.pin));
}

fn absolute(s: []const u8) ![]const u8 {
    if (!sign.handoverOk(s)) return error.BadValue;
    return s;
}

fn pinArg(s: ?[]const u8) ![]const u8 {
    const p = try args.need(s);
    if (!sign.validFingerprint(p)) return error.BadValue;
    return p;
}

fn versionArg(s: ?[]const u8) ![]const u8 {
    const v = try args.need(s);
    if (!stage.validVersion(v)) return error.BadVersion;
    return v;
}

/// `release request --root DIR --stage DIR --handover DIR --version X.Y.Z --fingerprint FPR`.
pub fn requestCommand(c: Ctx, argv: []const []const u8) !void {
    const raw = try args.pairs(enum { root, stage, handover, version, fingerprint }, argv);
    try request(c, .{
        .root = try args.path(try args.need(raw.get(.root))),
        .stage = try absolute(try args.need(raw.get(.stage))),
        .handover = try absolute(try args.need(raw.get(.handover))),
        .version = try versionArg(raw.get(.version)),
        .pin = try pinArg(raw.get(.fingerprint)),
    });
}

/// `release adopt --stage DIR --signed DIR --version X.Y.Z --fingerprint FPR --work DIR`.
pub fn adoptCommand(c: Ctx, argv: []const []const u8) !void {
    const raw = try args.pairs(enum { stage, signed, version, fingerprint, work }, argv);
    try adopt(c, .{
        .stage = try absolute(try args.need(raw.get(.stage))),
        .signed = try absolute(try args.need(raw.get(.signed))),
        .version = try versionArg(raw.get(.version)),
        .pin = try pinArg(raw.get(.fingerprint)),
        .work = try absolute(try args.need(raw.get(.work))),
    });
}
