// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The phases and the console answers of an expectation file (09-testing sec. 3), split from
//! `expect.zig` in D10.20.

/// The fixed commands an `ssh` directive may name (SC-02).
pub const Check = enum {
    doctor,
    stage,
    setup,
    greeter,
    session,
    locked,
    terminal,
    files,
    settings,
    light,
    /// 09-testing MX-04: the audit.
    lynis,
    /// 09-testing MX-09: the zethro repository from the runner's file server.
    repo,
    /// 09-testing MX-10: zethro-update, its undo, and the Zethro packages with the release.
    update,
    undo,
    versions,
    /// 09-testing MX-19: the owner's files and the firewall's, saved before an upgrade and
    /// verified after it.
    keepsave,
    keepverify,
    /// 09-testing MX-20: `layout` on the host, the disk read after the install; `swap`;
    /// `tables`, crypttab and fstab without a repeated line (H-43).
    layout,
    swap,
    tables,
    /// `zethro why` for every file Zethro wrote (why-check).
    why,
};

/// One step after the console phase: a command over SSH with its expectations, or a
/// screenshot by name (`a-z`, `0-9`, `-`, at most 32).
pub const Phase = union(enum) {
    ssh: struct { check: Check, expects: []const []const u8 },
    screendump: []const u8,
    /// Keys pressed together over QMP, as `qmp.validKeys` takes them.
    sendkey: []const u8,
    /// MX-14: the reset and the second boot's console, with that boot's allows.
    reboot: Boot,
    /// MX-16: seconds to wait, 1 to `max_sleep_s`.
    sleep: u16,
};

pub const max_sleep_s = 600;

/// One input on the console: when the expectation at `at` is met the runner types `reply` and
/// a newline (MX-20), or for an `unlock` line, with no reply, the cell's passphrase.
pub const Answer = struct { at: usize, reply: ?[]const u8 = null };

/// The second boot of MX-14: its console expectations to its `end`, its answers, and
/// the allows written after `reboot`, which replace the first boot's.
pub const Boot = struct {
    reset: bool = true, // false for `follow` (MX-20): the console goes on
    console: []const []const u8 = &.{},
    answers: []const Answer = &.{},
    allows: []const []const u8 = &.{},
};
