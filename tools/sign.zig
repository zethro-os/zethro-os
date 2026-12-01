// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The release key's pin and the signing handover (08-pipeline PB-04, RP-04, RL-11, RL-12):
//! the rules as pure functions; `sign_run.zig` runs gpg, gpgv and the files by them.
//!
//! Invariants: a fingerprint, a commit and a directory pass their checks before they are
//! written into the request (SC-01); a signature counts only as gpgv's status reports it:
//! one good signature by the pinned primary key, with SHA-512, and no other verdict.

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");

pub const fpr_len = 40;
/// The two files the signer writes (RL-11), sorted.
pub const signed_names = [_][]const u8{ "InRelease", "SHA256SUMS.sig" };
/// RL-12: a signature file is small; anything larger is not one.
pub const max_signed = 64 * 1024;
/// OpenPGP's number for SHA-512 in `VALIDSIG`.
const sha512 = "10";

fn upperHex(s: []const u8) bool {
    for (s) |c| if (!std.ascii.isDigit(c) and (c < 'A' or c > 'F')) return false;
    return true;
}

/// RP-04: 40 hexadecimal digits in capitals.
pub fn validFingerprint(f: []const u8) bool {
    return f.len == fpr_len and upperHex(f);
}

/// RP-04: the `.key` of `conf/repo.zon`.
pub fn pinOf(zon: []const u8) error{NoPin}![]const u8 {
    const tag = ".key = \"";
    const at = std.mem.indexOf(u8, zon, tag) orelse return error.NoPin;
    const rest = zon[at + tag.len ..];
    if (rest.len <= fpr_len or rest[fpr_len] != '"') return error.NoPin;
    if (!validFingerprint(rest[0..fpr_len])) return error.NoPin;
    return rest[0..fpr_len];
}

/// The tenth field of a colon listing's line.
fn field10(line: []const u8) ?[]const u8 {
    var f = std.mem.splitScalar(u8, line, ':');
    for (0..9) |_| _ = f.next() orelse return null;
    return f.next();
}

/// PB-04: the primary key's fingerprint of the one public key of `gpg --with-colons
/// --show-keys`; a subkey's `fpr` line is not the primary's.
pub fn publicFingerprint(colons: []const u8) error{ NoKey, SeveralKeys, SecretKey }![]const u8 {
    var found: ?[]const u8 = null;
    var after_pub = false;
    var it = std.mem.splitScalar(u8, colons, '\n');
    while (it.next()) |line| {
        if (std.mem.startsWith(u8, line, "sec:")) return error.SecretKey;
        if (std.mem.startsWith(u8, line, "pub:")) {
            if (found != null or after_pub) return error.SeveralKeys;
            after_pub = true;
        } else if (std.mem.startsWith(u8, line, "sub:")) {
            if (after_pub) return error.NoKey;
        } else if (after_pub and std.mem.startsWith(u8, line, "fpr:")) {
            const fpr = field10(line) orelse return error.NoKey;
            if (!validFingerprint(fpr)) return error.NoKey;
            found = fpr;
            after_pub = false;
        }
    }
    if (after_pub) return error.NoKey;
    return found orelse error.NoKey;
}

/// gpg listing the keys of the file `key` for `publicFingerprint`, in the private home `home`.
pub fn showKeys(home: []const u8, key: []const u8) [8][]const u8 {
    return .{
        "gpg", "--homedir", home, "--batch", "--no-autostart", "--with-colons", "--show-keys", key,
    };
}

/// True when the listing holds one public key and its primary fingerprint is `pin`.
pub fn isPin(colons: []const u8, pin: []const u8) bool {
    return std.mem.eql(u8, publicFingerprint(colons) catch return false, pin);
}

/// PB-04: the public half as `gpg --armor --export` writes it; otherwise it is binary.
pub fn armored(data: []const u8) bool {
    return std.mem.startsWith(u8, data, "-----BEGIN PGP PUBLIC KEY BLOCK-----\n");
}

/// RL-11: the handover is an absolute path of plain characters without `..`.
pub fn handoverOk(dir: []const u8) bool {
    _ = args.path(dir) catch return false;
    return dir[0] == '/' and std.mem.indexOf(u8, dir, "..") == null;
}

fn commitOk(s: []const u8) bool {
    if (s.len != 40) return false;
    for (s) |c| if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return false;
    return true;
}

pub const Request = struct {
    version: []const u8,
    commit: []const u8,
    fingerprint: []const u8,
    release_sha256: [32]u8,
    sums_sha256: [32]u8,
    /// `<handover>/<version>`.
    dir: []const u8,
};

/// RL-11: the text of `REQUEST`.
pub fn request(w: *Io.Writer, r: Request) !void {
    if (!commitOk(r.commit) or !validFingerprint(r.fingerprint) or !handoverOk(r.dir))
        return error.BadValue;
    try w.print("Zethro OS {s}: signing request (08-pipeline RL-11)\n", .{r.version});
    try w.print("commit {s}\nkey {s}\n\n", .{ r.commit, r.fingerprint });
    try w.print("{x}  request/Release\n", .{&r.release_sha256});
    try w.print("{x}  request/SHA256SUMS\n\n", .{&r.sums_sha256});
    try w.print("In {s}, in your own session, after reading both files:\n", .{r.dir});
    const gpg = "gpg -u {s} --digest-algo SHA512 ";
    try w.print(gpg ++ "--clearsign -o signed/InRelease request/Release\n", .{r.fingerprint});
    try w.print(
        gpg ++ "--detach-sign -o signed/SHA256SUMS.sig request/SHA256SUMS\n\n",
        .{r.fingerprint},
    );
    try w.writeAll("Then, as the build user, in the clone that staged the release:\n");
    try w.print("zig build release-adopt -Dsigned={s}/signed\n", .{r.dir});
}

/// RL-06: the line `release` ends with.
pub fn builtLine(buf: []u8, version: []const u8, signed: []const u8) ![]const u8 {
    return std.fmt.bufPrint(
        buf,
        "release: {s} built, waiting for signatures in {s}\n",
        .{ version, signed },
    );
}

/// RL-12: the signed directory holds exactly the two files.
pub fn signedSet(names: []const []const u8) error{ MissingFile, ExtraFile }!void {
    var seen: [signed_names.len]bool = @splat(false);
    for (names) |n| {
        const i = for (signed_names, 0..) |s, k| {
            if (std.mem.eql(u8, n, s)) break k;
        } else return error.ExtraFile;
        if (seen[i]) return error.ExtraFile;
        seen[i] = true;
    }
    for (seen) |s| if (!s) return error.MissingFile;
}

const begin_msg = "-----BEGIN PGP SIGNED MESSAGE-----\nHash: SHA512\n\n";
const begin_sig = "\n-----BEGIN PGP SIGNATURE-----\n";
const end_sig = "\n-----END PGP SIGNATURE-----\n";

/// RL-12: one clear-signed message with SHA-512, nothing before it or after its signature.
pub fn clearSigned(text: []const u8) error{NotClearSigned}!void {
    if (!std.mem.startsWith(u8, text, begin_msg)) return error.NotClearSigned;
    if (std.mem.count(u8, text, "-----BEGIN PGP") != 2) return error.NotClearSigned;
    const sig = std.mem.indexOf(u8, text, begin_sig) orelse return error.NotClearSigned;
    const end = std.mem.indexOf(u8, text, end_sig) orelse return error.NotClearSigned;
    if (end < sig or end + end_sig.len != text.len) return error.NotClearSigned;
}

const Verdict = error{ BadSignature, NotOneSignature, WrongKey, WrongDigest };

/// RL-12: gpgv's `--status-fd` lines: one `GOODSIG`, one `VALIDSIG` by the pinned primary
/// key with SHA-512, and no other verdict.
pub fn status(text: []const u8, pin: []const u8) Verdict!void {
    const refused = [_][]const u8{
        "BADSIG", "ERRSIG", "EXPSIG", "EXPKEYSIG", "REVKEYSIG", "NO_PUBKEY",
    };
    var good: usize = 0;
    var valid: ?[]const u8 = null;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |line| {
        const prefix = "[GNUPG:] ";
        if (!std.mem.startsWith(u8, line, prefix)) continue;
        var f = std.mem.tokenizeScalar(u8, line[prefix.len..], ' ');
        const kw = f.next() orelse continue;
        for (refused) |r| if (std.mem.eql(u8, kw, r)) return error.BadSignature;
        if (std.mem.eql(u8, kw, "GOODSIG")) good += 1;
        if (std.mem.eql(u8, kw, "VALIDSIG")) {
            if (valid != null) return error.NotOneSignature;
            valid = line[prefix.len + kw.len + 1 ..];
        }
    }
    if (good != 1) return error.NotOneSignature;
    var v = std.mem.tokenizeScalar(u8, valid orelse return error.NotOneSignature, ' ');
    var fields: [10][]const u8 = undefined;
    for (&fields) |*x| x.* = v.next() orelse return error.NotOneSignature;
    if (!std.mem.eql(u8, fields[9], pin)) return error.WrongKey;
    if (!std.mem.eql(u8, fields[7], sha512)) return error.WrongDigest;
}

test {
    _ = @import("sign_test.zig");
}
