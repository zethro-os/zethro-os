// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `release verify` (08-pipeline RL-08): a published release as a user sees it. The sums,
//! their signature and the key from `<address>images/<release>/`, the signature checked with
//! gpgv against that key; the published `zethro-verify` against the sums (D10.14), then each
//! image against the sums and by that copy (RP-10); the
//! repository by apt with that key, and its keyring package at the release's version.
//!
//! Invariants: the address passes `addressOk` before it reaches curl or apt (SC-01); an image
//! name of the sums passes `images` before it becomes a path; curl, gpgv and apt-get by
//! argument vector (ZT-03); the pin passes `sign.validFingerprint` first; writes stay below
//! the work directory (SC-11).

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const keyring = @import("keyring.zig");
const sha256 = @import("sha256.zig");
const fetch = @import("fetch_base.zig");
const point_run = @import("point_run.zig");
const sign = @import("sign.zig");
const stage = @import("stage.zig");

const loopback = "http://127.0.0.1:";

/// HTTPS as `keyring.validUrl` accepts it, or `http://127.0.0.1:<port>/` (RL-09).
pub fn addressOk(url: []const u8) bool {
    if (std.mem.startsWith(u8, url, "https://")) return keyring.validUrl(url);
    if (!std.mem.startsWith(u8, url, loopback)) return false;
    const port = url[loopback.len..];
    if (port.len < 2 or port.len > 6 or port[port.len - 1] != '/') return false;
    for (port[0 .. port.len - 1]) |c| if (!std.ascii.isDigit(c)) return false;
    return true;
}

/// curl for one file: HTTPS with redirects kept to HTTPS, as PB-05 fetches; on the loopback
/// plain HTTP and no redirect.
pub fn curlArgv(url: []const u8, out: []const u8) [12][]const u8 {
    if (std.mem.startsWith(u8, url, "https://")) return fetch.curlArgv(url, out);
    return .{
        "curl",       "-fsS", "--proto", "=http", "--globoff", "--noproxy", "127.0.0.1",
        "--max-time", "3600", "-o",      out,     url,
    };
}

/// RP-10: `zethro-verify` on one image in the current directory, with the published key and
/// the pin of `conf/repo.zon`, which for a rehearsal is the test key's.
pub fn verifierArgv(
    verifier: []const u8,
    key: []const u8,
    sums: []const u8,
    sig: []const u8,
    pin: []const u8,
    image: []const u8,
) [10][]const u8 {
    return .{
        verifier, "--key", key, "--sums", sums, "--sig", sig, "--fingerprint", pin, image,
    };
}

pub const Ctx = point_run.Ctx;

pub const Image = struct { name: []const u8, hex: []const u8 };

fn imageName(n: []const u8) bool {
    const pre = "zethro-os-";
    if (!std.mem.startsWith(u8, n, pre)) return false;
    const rest = n[pre.len..];
    const dash = std.mem.indexOfScalar(u8, rest, '-') orelse return false;
    const v = rest[0..dash];
    if (v.len == 0) return false;
    for (v) |c| if (!std.ascii.isDigit(c) and c != '.') return false;
    const tail = rest[dash..];
    return std.mem.eql(u8, tail, "-server-amd64.iso") or std.mem.eql(
        u8,
        tail,
        "-desktop-amd64.iso",
    );
}

/// D10.14: `zethro-verify-<release>-amd64`, the program published beside the images.
fn verifierNamed(n: []const u8, version: []const u8) bool {
    var buf: [64]u8 = undefined;
    const want = stage.verifierName(&buf, version) catch return false;
    return std.mem.eql(u8, n, want);
}

pub const Published = struct { images: []const Image, verifier: Image };

/// The two product images and the verifier of `SHA256SUMS`, and nothing else.
pub fn images(arena: std.mem.Allocator, text: []const u8, version: []const u8) !Published {
    var out: std.ArrayList(Image) = .empty;
    var bin: ?Image = null;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |line| {
        if (line.len == 0) continue;
        if (line.len < 67 or !std.mem.eql(u8, line[64..66], "  ")) return error.BadSums;
        for (line[0..64]) |c|
            if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return error.BadSums;
        const img: Image = .{ .name = line[66..], .hex = line[0..64] };
        if (verifierNamed(img.name, version)) {
            if (bin != null) return error.BadSums;
            bin = img;
        } else if (imageName(img.name)) try out.append(arena, img) else return error.BadSums;
    }
    if (out.items.len != 2 or bin == null) return error.BadSums;
    return .{ .images = out.items, .verifier = bin.? };
}

/// The `zethro` source of RP-02 at `url` with the key at `key`.
pub fn sources(w: *Io.Writer, url: []const u8, key: []const u8) Io.Writer.Error!void {
    try w.print(
        "Types: deb\nURIs: {s}\nSuites: zethro\nComponents: main\nSigned-By: {s}\n",
        .{ url, key },
    );
}

pub fn majorMinor(buf: []u8, version: []const u8) ![]const u8 {
    const dot = std.mem.lastIndexOfScalar(u8, version, '.') orelse return error.BadVersion;
    return std.fmt.bufPrint(buf, "{s}", .{version[0..dot]});
}

/// The `href` values of `page` that start with `prefix`, the prefix taken off.
pub fn siteLinks(
    arena: std.mem.Allocator,
    page: []const u8,
    prefix: []const u8,
) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    const attr = "href=\"";
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, page, i, attr)) |at| {
        const start = at + attr.len;
        const end = std.mem.indexOfScalarPos(u8, page, start, '"') orelse return error.BadPage;
        const v = page[start..end];
        if (std.mem.startsWith(u8, v, prefix)) try out.append(arena, v[prefix.len..]);
        i = end;
    }
    return out.items;
}

/// Every verified file linked, and no other link below the images.
pub fn linksCover(links: []const []const u8, verified: []const []const u8) bool {
    return within(verified, links) and within(links, verified);
}

/// Each of `these` is one of `those`.
fn within(these: []const []const u8, those: []const []const u8) bool {
    for (these) |a| {
        const found = for (those) |b| {
            if (std.mem.eql(u8, a, b)) break true;
        } else false;
        if (!found) return false;
    }
    return true;
}

fn get(c: Ctx, url: []const u8, out: []const u8) !void {
    _ = try c.run(&curlArgv(url, out));
}

const Opts = struct {
    url: []const u8,
    version: []const u8,
    work: []const u8,
    user: []const u8,
    /// The key's fingerprint `zethro-verify` is told to pin (RP-10).
    pin: []const u8,
    /// The staged site, whose download links must name the files verified.
    site: ?[]const u8,
};

/// The site's download links name the files verified, and no other below the images.
fn checkSite(c: Ctx, site: []const u8, dir: []const u8, pub_: Published) !void {
    const page_path = try c.path(site, "download.html");
    const page = try Io.Dir.cwd().readFileAlloc(c.io, page_path, c.arena, .limited(1 << 20));
    const verified = [_][]const u8{
        "SHA256SUMS",        "SHA256SUMS.sig",   stage.public_name, pub_.images[0].name,
        pub_.images[1].name, pub_.verifier.name,
    };
    if (!linksCover(try siteLinks(c.arena, page, dir), &verified)) return error.SiteLinks;
    const line = "release-verify: the site links the {d} files below {s}\n";
    try c.w.print(line, .{ verified.len, dir });
}

/// D10.14: the published verifier against the signed sums.
pub fn checkVerifier(c: Ctx, path: []const u8, hex: []const u8) !void {
    var want: [32]u8 = undefined;
    _ = try std.fmt.hexToBytes(&want, hex);
    if (!try sha256.matches(c.gpa, c.io, Io.Dir.cwd(), path, want)) {
        const name = std.fs.path.basename(path);
        try c.w.print("release-verify: {s} does not match SHA256SUMS\n", .{name});
        return error.VerifierChecksum;
    }
}

/// The published `zethro-verify` fetched, checked and made executable (D10.14, RP-10); the
/// path of that copy, the one run on the images.
fn fetchVerifier(c: Ctx, o: Opts, dir: []const u8, bin: Image) ![]const u8 {
    const p = try c.path(o.work, bin.name);
    try get(c, try std.fmt.allocPrint(c.arena, "{s}{s}", .{ dir, bin.name }), p);
    try checkVerifier(c, p, bin.hex);
    try Io.Dir.cwd().setFilePermissions(c.io, p, .fromMode(0o755), .{});
    try c.w.print("release-verify: {s} matches SHA256SUMS\n", .{bin.name});
    return p;
}

/// Each image fetched and checked against the signed sums, then removed.
fn checkImages(c: Ctx, o: Opts, dir: []const u8, pub_: Published, key: []const u8) !void {
    const cwd = Io.Dir.cwd();
    const sums = try c.path(o.work, "SHA256SUMS");
    const sig = try c.path(o.work, "SHA256SUMS.sig");
    const verifier = try fetchVerifier(c, o, dir, pub_.verifier);
    for (pub_.images) |img| {
        const p = try c.path(o.work, img.name);
        try get(c, try std.fmt.allocPrint(c.arena, "{s}{s}", .{ dir, img.name }), p);
        var want: [32]u8 = undefined;
        _ = try std.fmt.hexToBytes(&want, img.hex);
        if (!try sha256.matches(c.gpa, c.io, cwd, p, want)) return error.ImageChecksum;
        const argv = verifierArgv(verifier, key, sums, sig, o.pin, img.name);
        _ = try c.runIn(o.work, &argv);
        try c.w.print("release-verify: zethro-verify accepts {s}\n", .{img.name});
        try cwd.deleteFile(c.io, p);
        try c.w.print("release-verify: {s} matches SHA256SUMS\n", .{img.name});
    }
}

fn aptGet(c: Ctx, opts: []const []const u8, tail: []const []const u8) ![]const []const u8 {
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.append(c.arena, "apt-get");
    try argv.appendSlice(c.arena, opts);
    try argv.appendSlice(c.arena, tail);
    return argv.items;
}

/// The repository by apt with the published key alone; its keyring at the release's version.
fn checkRepo(c: Ctx, o: Opts, key: []const u8) !void {
    const a = try c.path(o.work, "apt");
    var src: Io.Writer.Allocating = .init(c.arena);
    try sources(&src.writer, o.url, key);
    try point_run.aptDir(c, a, src.written());
    const opts = try point_run.aptOpts(c, a, o.user);
    _ = try c.run(try aptGet(c, opts, &.{ "-q", "update" }));
    const dl = try c.path(o.work, "dl");
    try Io.Dir.cwd().createDirPath(c.io, dl);
    _ = try c.runIn(dl, try aptGet(c, opts, &.{ "-q", "download", "zethro-keyring" }));
    const name = try std.fmt.allocPrint(c.arena, "zethro-keyring_{s}_all.deb", .{o.version});
    _ = Io.Dir.cwd().statFile(c.io, try c.path(dl, name), .{}) catch
        return error.KeyringVersion;
}

/// RL-08: the fetched key is the pinned one, checked here before it verifies anything; the
/// published verifier's own comparison is that of a program not yet trusted.
fn pinned(c: Ctx, o: Opts, key: []const u8) !void {
    const home = try c.path(o.work, "gnupg");
    try Io.Dir.cwd().createDirPath(c.io, home);
    try Io.Dir.cwd().setFilePermissions(c.io, home, .fromMode(0o700), .{});
    if (sign.isPin(try c.run(&sign.showKeys(home, key)), o.pin)) return;
    try c.w.print("release-verify: the published key is not {s}\n", .{o.pin});
    return error.WrongKey;
}

fn verifyRelease(c: Ctx, given: Opts) !void {
    const cwd = Io.Dir.cwd();
    try cwd.deleteTree(c.io, given.work);
    try cwd.createDirPath(c.io, given.work);
    // apt reads absolute paths alone (E, D10.2).
    var o = given;
    o.work = try cwd.realPathFileAlloc(c.io, given.work, c.arena);
    var dbuf: [64]u8 = undefined;
    const images_dir = try stage.imagesDir(&dbuf, o.version);
    const dir = try std.fmt.allocPrint(c.arena, "{s}{s}/", .{ o.url, images_dir });
    const sums = try c.path(o.work, "SHA256SUMS");
    const sig = try c.path(o.work, "SHA256SUMS.sig");
    const key = try c.path(o.work, stage.public_name);
    for ([_][]const u8{ sums, sig, key }) |p| {
        const url = try std.fmt.allocPrint(c.arena, "{s}{s}", .{ dir, std.fs.path.basename(p) });
        try get(c, url, p);
    }
    try pinned(c, o, key);
    _ = try c.run(&.{ "gpgv", "--keyring", key, sig, sums });
    const text = try cwd.readFileAlloc(c.io, sums, c.arena, .limited(1 << 16));
    const published = try images(c.arena, text, o.version);
    if (o.site) |site| try checkSite(c, site, dir, published);
    try checkImages(c, o, dir, published, key);
    try checkRepo(c, o, key);
    const done = "release-verify: {s} release {s}: signature, images and repository verified\n";
    try c.w.print(done, .{ o.url, o.version });
}

fn pinOf(pin: []const u8) ![]const u8 {
    if (!sign.validFingerprint(pin)) return error.BadFingerprint;
    return pin;
}

/// `release verify --url URL --version X.Y.Z --work DIR --user NAME --pin FPR
/// [--site DIR]`.
pub fn command(c: Ctx, argv: []const []const u8) !void {
    const raw = try args.pairs(enum { url, version, work, user, site, pin }, argv);
    const url = try args.need(raw.get(.url));
    if (!addressOk(url)) return error.BadAddress;
    const version = try args.need(raw.get(.version));
    if (!stage.validVersion(version)) return error.BadVersion;
    try verifyRelease(c, .{
        .url = url,
        .version = version,
        .work = try args.path(try args.need(raw.get(.work))),
        .user = try args.user(try args.need(raw.get(.user))),
        .pin = try pinOf(try args.need(raw.get(.pin))),
        .site = if (raw.get(.site)) |p| try args.path(p) else null,
    });
}

test {
    _ = @import("verify_test.zig");
}
