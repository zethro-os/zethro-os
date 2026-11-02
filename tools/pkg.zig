// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! `zig build pkg` (08-pipeline sec. 1 and 3, RP-01): the Debian packages of the Zethro tools,
//! `zethro-setup` with its unit (03-installer ST-08), `zethro-doctor` (09-testing sec. 5),
//! `zethro-theme` (04-desktop TH-01) and `zethro-keyring` (08-pipeline RP-02), each by
//! `dpkg-deb` from a tree written under the output directory. The setup unit is enabled by a
//! link in `multi-user.target.wants` inside the package, so no package has a maintainer
//! script (07-security sec. 5).
//!
//! Invariants: the package name is one of the table's, the version passes the Debian version
//! grammar and every path the allow-list of `args.zig` (SC-02); `dpkg-deb` runs by argument
//! vector (ZT-03); writes stay under the output directory (SC-11); modes are set, not left
//! to the umask.

const std = @import("std");
const Io = std.Io;
const args = @import("args.zig");
const pkglist = @import("pkglist.zig");
const keyring = @import("keyring.zig");
const epoch = @import("epoch.zig");
const pkg_changelog = @import("pkg_changelog.zig");
const pkg_doc = @import("pkg_doc.zig");

/// RP-08: the package changelog from `conf/releases.zon` (`pkg_changelog.zig`).
pub const Release = pkg_changelog.Release;
pub const parseReleases = pkg_changelog.parseReleases;

pub fn changelog(
    w: *Io.Writer,
    p: Package,
    version: []const u8,
    releases: []const Release,
    secs: i64,
) !void {
    return pkg_changelog.changelog(w, @tagName(p), version, releases, secs);
}

pub const Package = enum {
    @"zethro-setup",
    @"zethro-doctor",
    @"zethro-theme",
    @"zethro-examples",
    @"zethro-keyring",
    @"zethro-update",
    @"zethro-doc",
};

/// A file of the repository and where the package installs it, with its mode.
pub const File = struct { from: []const u8, to: []const u8, mode: std.posix.mode_t };

/// What a package holds besides its binary in `usr/sbin`, its dependencies and description.
pub const Spec = struct {
    files: []const File,
    /// Units enabled by a link the package ships (ST-08).
    enabled: []const []const u8,
    depends: []const u8,
    description: []const u8,
    /// `all` for a package without a binary (the theme).
    arch: []const u8 = "amd64",
    section: []const u8 = "admin",
    /// Symbolic links, `{path, target}`.
    links: []const [2][]const u8 = &.{},
    /// 05 DV-06: the documents of `pkg_doc.doc_dirs`.
    docs: bool = false,
};

/// 05 DV-03: a manual page of `conf/man/`, to its section's directory.
fn man(comptime page: []const u8) File {
    const to = "usr/share/man/man" ++ page[page.len - 1 ..] ++ "/" ++ page;
    return .{ .from = "conf/man/" ++ page, .to = to, .mode = 0o644 };
}

/// The files of the tool packages, at module level so their slices outlive `spec`.
const setup_files = [_]File{
    .{
        .from = "conf/systemd/zethro-setup.service",
        .to = unit_dir ++ "/zethro-setup.service",
        .mode = 0o644,
    },
    // 04-desktop LY-10: LightDM's session-setup-script, which the desktop's config names.
    .{ .from = "conf/lightdm/greeter-end.sh", .to = "usr/lib/zethro/greeter-end", .mode = 0o755 },
    man("zethro-setup.8"),
};
const doctor_files = [_]File{ man("zethro.1"), man("zethro-doctor.1") };
const update_files = [_]File{man("zethro-update.8")};
const keyring_files = [_]File{man("zethro-verify.1")}; // 08 RP-10, 05 DV-03

/// 05 DV-06: the documents, no binary and no dependency.
const doc_spec: Spec = .{
    .files = &.{},
    .enabled = &.{},
    .depends = "",
    .description = "Zethro OS documents\n The specification and the guides of Zethro OS, in " ++
        "/usr/share/doc/zethro (05-shell-tools DV-06).",
    .arch = "all",
    .section = "doc",
    .docs = true,
};

/// D10.7, D10.13: what users run, the doctor and `zethro-verify` (RP-10), in `/usr/bin`.
pub fn exeDir(p: Package) []const u8 {
    return if (p == .@"zethro-doctor" or p == .@"zethro-keyring") "usr/bin" else "usr/sbin";
}

pub fn exeName(p: Package) []const u8 {
    return if (p == .@"zethro-keyring") "zethro-verify" else @tagName(p);
}

pub fn spec(p: Package) Spec {
    return switch (p) {
        .@"zethro-setup" => .{
            .files = &setup_files,
            .enabled = &.{"zethro-setup.service"},
            .depends = "apt, dpkg",
            .description = "Zethro OS stage 2\n Turns a Debian 13 system into Zethro OS " ++
                "(03-installer sec. 3).",
        },
        .@"zethro-doctor" => .{
            .files = &doctor_files,
            .enabled = &.{},
            // 05 ZW-01, D10.7: `zethro` answered by the doctor; the old path for old updaters.
            .links = &.{
                .{ "usr/bin/zethro", "zethro-doctor" },
                .{ "usr/sbin/zethro-doctor", "../bin/zethro-doctor" },
            },
            .depends = "nftables, iproute2, util-linux",
            .description = "Zethro OS checker\n Verifies a running Zethro OS system, one line " ++
                "per requirement (09-testing sec. 5).",
        },
        .@"zethro-theme" => .{
            .files = &.{},
            .enabled = &.{},
            // TH-05: the generated CSS imports Orchis.
            .depends = "papirus-icon-theme, orchis-gtk-theme",
            .description = "Zethro OS look\n GTK themes, icons, the mark, wallpapers, terminal " ++
                "scheme and login screen of Zethro OS (04-desktop sec. 2).",
            .arch = "all",
            .section = "x11",
        },
        .@"zethro-examples" => .{
            .files = &examples,
            .enabled = &.{},
            .depends = "make, gcc, python3",
            .description = "Zethro OS examples\n A C program, a Python script and a Zig program " ++
                "with a Makefile, in /usr/share/zethro/examples (05-shell-tools DV-01).",
            .arch = "all",
            .section = "devel",
        },
        .@"zethro-update" => .{
            .files = &update_files,
            .enabled = &.{},
            .depends = "apt, zethro-setup, zethro-doctor, zethro-keyring",
            .description = "Zethro OS updater\n Moves a system to the current release of the " ++
                "zethro repository, and undoes it (08-pipeline sec. 4).",
        },
        .@"zethro-doc" => doc_spec,
        .@"zethro-keyring" => .{
            .files = &keyring_files,
            .enabled = &.{},
            .depends = "apt",
            .description = "Zethro OS repository key\n The public key of the zethro apt " ++
                "repository, its source (08-pipeline RP-02) and zethro-verify (RP-10).",
        },
    };
}

/// `DEBIAN/conffiles`: the keyring's source, so a local change is kept on upgrade.
pub fn conffiles(p: Package) []const u8 {
    return if (p == .@"zethro-keyring") "/" ++ keyring.sources_path ++ "\n" else "";
}

const unit_dir = "usr/lib/systemd/system";

/// 05-shell-tools DV-01: the four files of `examples/`.
const examples = blk: {
    const names = [_][]const u8{ "hello.c", "hello.py", "hello.zig", "Makefile" };
    var out: [names.len]File = undefined;
    for (names, 0..) |n, i| out[i] = .{
        .from = "examples/" ++ n,
        .to = "usr/share/zethro/examples/" ++ n,
        .mode = 0o644,
    };
    break :blk out;
};

pub const Options = struct {
    name: Package,
    /// The built binary, installed in `usr/sbin`; a tool package has one.
    exe: ?[]const u8,
    /// A tree copied as it is, files 0644; the theme package has one.
    tree: ?[]const u8,
    /// The repository root, where the files of the spec are read.
    root: []const u8,
    /// Debian version of the package, the manifest version.
    version: []const u8,
    /// Directory the tree and the package are written to.
    out: []const u8,
    /// The keyring's public key file and the repository's address (RP-02, RP-04).
    key: ?[]const u8 = null,
    url: ?[]const u8 = null,
    /// 08-pipeline PB-01: the commit date for `dpkg-deb`, with the environment it runs in.
    epoch: ?[]const u8 = null,
    environ: ?*const std.process.Environ.Map = null,
};

const Opt = enum { name, exe, tree, root, version, out, key, url };

pub fn parseArgs(argv: []const []const u8) args.Error!Options {
    const raw = try args.pairs(Opt, argv);
    const version = try args.need(raw.get(.version));
    if (!pkglist.validVersion(version)) return error.BadValue;
    const name = try args.oneOf(Package, try args.need(raw.get(.name)));
    // A binary for the tools, a tree for the theme, neither for the examples.
    const wants_tree = name == .@"zethro-theme";
    const wants_exe = switch (name) {
        .@"zethro-setup", .@"zethro-doctor", .@"zethro-update", .@"zethro-keyring" => true,
        else => false,
    };
    if (wants_tree != (raw.get(.tree) != null)) return error.MissingOption;
    if (wants_exe != (raw.get(.exe) != null)) return error.BadValue;
    const wants_key = name == .@"zethro-keyring";
    const key_given = raw.get(.key) != null or raw.get(.url) != null;
    if (!wants_key and key_given) return error.BadValue;
    if (wants_key and (raw.get(.key) == null or raw.get(.url) == null)) return error.MissingOption;
    const url = raw.get(.url);
    if (url) |u| if (!keyring.validUrl(u)) return error.BadValue;
    return .{
        .name = name,
        .exe = if (raw.get(.exe)) |e| try args.path(e) else null,
        .tree = if (raw.get(.tree)) |t| try args.path(t) else null,
        .root = try args.path(try args.need(raw.get(.root))),
        .version = version,
        .out = try args.path(try args.need(raw.get(.out))),
        .key = if (raw.get(.key)) |k| try args.path(k) else null,
        .url = url,
    };
}

/// The `DEBIAN/control` of the package.
pub fn control(w: *Io.Writer, p: Package, version: []const u8) Io.Writer.Error!void {
    const s = spec(p);
    // 05 DV-06: the documents depend on nothing.
    const dep: [2][]const u8 = if (s.depends.len == 0) .{ "", "" } else .{ "Depends: ", "\n" };
    try w.print(
        \\Package: {t}
        \\Version: {s}
        \\Architecture: {s}
        \\Maintainer: Zethro OS <zethro.nest@gmail.com>
        \\{s}{s}{s}Section: {s}
        \\Priority: optional
        \\Description: {s}
        \\
    , .{ p, version, s.arch, dep[0], s.depends, dep[1], s.section, s.description });
}

/// `<name>_<version>_<arch>.deb`, allocated in `arena`.
pub fn debName(arena: std.mem.Allocator, p: Package, version: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "{t}_{s}_{s}.deb", .{ p, version, spec(p).arch });
}

/// Writes the tree under `<out>/<name>` and the package beside it; returns its path.
fn build(gpa: std.mem.Allocator, arena: std.mem.Allocator, io: Io, o: Options) ![]const u8 {
    const cwd = Io.Dir.cwd();
    const s = spec(o.name);
    const tree = try std.fmt.allocPrint(arena, "{s}/{t}", .{ o.out, o.name });
    try cwd.deleteTree(io, tree);
    var root = try cwd.createDirPathOpen(io, tree, .{ .open_options = .{ .iterate = true } });
    defer root.close(io);
    var src = try cwd.openDir(io, o.root, .{});
    defer src.close(io);
    try root.createDirPath(io, "DEBIAN");
    var ctl: Io.Writer.Allocating = .init(arena);
    try control(&ctl.writer, o.name, o.version);
    try place(io, root, "DEBIAN/control", ctl.written(), 0o644);
    if (o.exe) |exe| {
        const to = try std.fmt.allocPrint(arena, "{s}/{s}", .{ exeDir(o.name), exeName(o.name) });
        try copy(io, cwd, exe, root, to, 0o755);
    }
    if (o.tree) |t| try copyTree(arena, io, cwd, t, root);
    for (s.files) |f| try copy(io, src, f.from, root, f.to, f.mode);
    if (s.docs) _ = try pkg_doc.copyDocs(arena, io, src, root);
    if (o.key) |k| {
        // RP-02: the public key and the source naming it, a conffile.
        try copy(io, cwd, k, root, keyring.key_path, 0o644);
        var text: Io.Writer.Allocating = .init(arena);
        try keyring.sources(&text.writer, o.url.?);
        try root.createDirPath(io, std.fs.path.dirname(keyring.sources_path).?);
        try place(io, root, keyring.sources_path, text.written(), 0o644);
        try place(io, root, "DEBIAN/conffiles", conffiles(o.name), 0o644);
    }
    for (s.links) |l| {
        try root.createDirPath(io, std.fs.path.dirname(l[0]).?);
        try root.symLink(io, l[1], l[0], .{});
    }
    try pkg_doc.writeDocDir(arena, io, root, o);
    for (s.enabled) |unit| {
        // ST-08: enabled by the package itself, no maintainer script.
        try root.createDirPath(io, unit_dir ++ "/multi-user.target.wants");
        const wants = unit_dir ++ "/multi-user.target.wants/{s}";
        const link = try std.fmt.allocPrint(arena, wants, .{unit});
        try root.symLink(io, try std.fmt.allocPrint(arena, "../{s}", .{unit}), link, .{});
    }
    try fixDirModes(arena, io, root);
    const name = try debName(arena, o.name, o.version);
    const deb = try std.fmt.allocPrint(arena, "{s}/{s}", .{ o.out, name });
    const part = try std.fmt.allocPrint(arena, "{s}.part", .{deb});
    // PB-01: dpkg-deb takes its times from SOURCE_DATE_EPOCH; without a date, the current time.
    var env: ?std.process.Environ.Map = null;
    if (o.epoch) |e| env = try epoch.withDate(arena, o.environ.?, e);
    const res = try std.process.run(gpa, io, .{
        .environ_map = if (env) |*m| m else null,
        .argv = &.{ "dpkg-deb", "--root-owner-group", "-Zxz", "--build", tree, part },
        .stdout_limit = .limited(1 << 16),
        .stderr_limit = .limited(1 << 16),
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    if (!res.term.success()) return error.DpkgDebFailed;
    try Io.Dir.rename(cwd, part, cwd, deb, io);
    return deb;
}

/// Writes `data` at `path` below `root` with `mode`, set explicitly, not by the umask.
pub fn place(
    io: Io,
    root: Io.Dir,
    path: []const u8,
    data: []const u8,
    mode: std.posix.mode_t,
) !void {
    try root.writeFile(io, .{ .sub_path = path, .data = data });
    const f = try root.openFile(io, path, .{});
    defer f.close(io);
    try f.setPermissions(io, .fromMode(mode));
}

fn copy(
    io: Io,
    from_dir: Io.Dir,
    from: []const u8,
    root: Io.Dir,
    to: []const u8,
    mode: std.posix.mode_t,
) !void {
    if (std.fs.path.dirname(to)) |d| try root.createDirPath(io, d);
    try Io.Dir.copyFile(from_dir, from, root, to, io, .{ .permissions = .fromMode(mode) });
}

/// Every file below `from` to the same path below `root`, mode 0644.
fn copyTree(arena: std.mem.Allocator, io: Io, cwd: Io.Dir, from: []const u8, root: Io.Dir) !void {
    var src = try cwd.openDir(io, from, .{ .iterate = true });
    defer src.close(io);
    var walker = try src.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |e| {
        if (e.kind == .file) try copy(io, src, e.path, root, e.path, 0o644);
    }
}

/// Every directory of the tree to 0755: root-owned and not group-writable in the package.
fn fixDirModes(arena: std.mem.Allocator, io: Io, root: Io.Dir) !void {
    try root.setPermissions(io, .fromMode(0o755));
    var walker = try root.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |e| {
        if (e.kind != .directory) continue;
        var dir = try root.openDir(io, e.path, .{ .iterate = true });
        defer dir.close(io);
        try dir.setPermissions(io, .fromMode(0o755));
    }
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    var buf: [1024]u8 = undefined;
    var stdout: Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &stdout.interface;
    const argv = try init.minimal.args.toSlice(arena);
    var o = parseArgs(argv[1..]) catch |err| {
        try w.print("pkg: {t}\nusage: pkg --name PACKAGE --exe BIN --root DIR --version V " ++
            "--out DIR\n", .{err});
        try w.flush();
        return 2;
    };
    o.environ = init.environ_map;
    o.epoch = try epoch.resolve(init.gpa, arena, init.io, o.root, init.environ_map);
    const deb = build(init.gpa, arena, init.io, o) catch |err| {
        try w.print("pkg: failed: {t}\n", .{err});
        try w.flush();
        return 1;
    };
    try w.print("pkg: {s}\n", .{deb});
    try w.flush();
    return 0;
}

test {
    _ = @import("pkg_test.zig");
    _ = @import("pkg_doc.zig");
}
