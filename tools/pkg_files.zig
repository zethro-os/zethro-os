// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The files and specification types of the packages of `pkg.zig`, kept apart so each file
//! stays within STANDARD CS-04 (08-pipeline sec. 3).

const std = @import("std");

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
pub const setup_files = [_]File{
    .{
        .from = "conf/systemd/zethro-setup.service",
        .to = unit_dir ++ "/zethro-setup.service",
        .mode = 0o644,
    },
    // 04-desktop LY-10: LightDM's session-setup-script, which the desktop's config names.
    .{ .from = "conf/lightdm/greeter-end.sh", .to = "usr/lib/zethro/greeter-end", .mode = 0o755 },
    man("zethro-setup.8"),
};
pub const doctor_files = [_]File{ man("zethro.1"), man("zethro-doctor.1") };
pub const update_files = [_]File{man("zethro-update.8")};

/// 05 DV-06: the documents, no binary and no dependency.
pub const doc_spec: Spec = .{
    .files = &.{},
    .enabled = &.{},
    .depends = "",
    .description = "Zethro OS documents\n The specification and the guides of Zethro OS, in " ++
        "/usr/share/doc/zethro (05-shell-tools DV-06).",
    .arch = "all",
    .section = "doc",
    .docs = true,
};

pub const unit_dir = "usr/lib/systemd/system";

/// 05-shell-tools DV-01: the four files of `examples/`.
pub const examples = blk: {
    const names = [_][]const u8{ "hello.c", "hello.py", "hello.zig", "Makefile" };
    var out: [names.len]File = undefined;
    for (names, 0..) |n, i| out[i] = .{
        .from = "examples/" ++ n,
        .to = "usr/share/zethro/examples/" ++ n,
        .mode = 0o644,
    };
    break :blk out;
};

/// 08 RP-10: the verifier, a binary in `/usr/bin`, its page, no dependency.
const verify_files = [_]File{man("zethro-verify.1")};
pub const verify_spec: Spec = .{
    .files = &verify_files,
    .enabled = &.{},
    .depends = "",
    .description = "Zethro OS release verifier\n Checks a Zethro OS release against the " ++
        "release key and nothing else (08-pipeline RP-10).",
};
