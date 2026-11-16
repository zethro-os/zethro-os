// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The files only a test image carries (03-installer IN-06; SC-10): the sudoers entry that
//! lets the test user run stage 2 and the doctor, and on the desktop test image the LightDM
//! drop-in that logs the test user in after the greeter has shown. Fixed text; never in a
//! published image.

const std = @import("std");

/// IN-06: `/etc/sudoers.d/90-zethro-test` of a test image.
pub const sudoers = "# Test images only (03-installer IN-06; SC-10): stage 2 again, " ++
    "the doctor, the audit (09-testing MX-04), apt-get update of the zethro source (MX-09), " ++
    "zethro-update and its undo (MX-10)." ++
    "\ntester ALL=(root) NOPASSWD: /usr/sbin/zethro-setup, /usr/sbin/zethro-doctor, " ++
    "/usr/sbin/lynis, /usr/sbin/zethro-update \"\", /usr/sbin/zethro-update --undo, " ++
    "/usr/bin/apt-get -o " ++
    "Dir\\:\\:Etc\\:\\:SourceList\\=/etc/apt/sources.list.d/zethro.sources -o " ++
    "Dir\\:\\:Etc\\:\\:SourceParts\\=- update\n";

/// IN-06: `/etc/lightdm/lightdm.conf.d/90-zethro-test.conf` of the desktop test image.
pub const autologin = "# Test images only (03-installer IN-06; SC-10): the test user " ++
    "logs in after the greeter has shown for 30 seconds.\n[Seat:*]\nautologin-user=tester\n" ++
    "autologin-user-timeout=30\n";

/// IN-06, 09-testing MX-17: `zethro-test-doctor.service` of the options variant, which has no
/// SSH: the doctor once stage 2 is done, before the login prompts, its lines on the console.
pub const doctor_unit = "# Test images only (03-installer IN-06; SC-10): the doctor on the " ++
    "serial console after stage 2, since the strict profile turns SSH off (09-testing MX-17)." ++
    "\n[Unit]\nDescription=Zethro doctor on the console, test image\n" ++
    "After=zethro-setup.service\nBefore=getty.target serial-getty@ttyS0.service\n" ++
    "ConditionPathExists=/var/lib/zethro/setup.done\n" ++
    "\n[Service]\nType=oneshot\nExecStart=/usr/sbin/zethro-doctor\nSuccessExitStatus=2\n" ++
    "StandardOutput=journal+console\nStandardError=journal+console\n" ++
    "\n[Install]\nWantedBy=multi-user.target\n";

const testing = std.testing;

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

test "test autologin: the test user after 30 seconds of greeter, test images only" {
    const s = autologin;
    try testing.expect(std.mem.startsWith(u8, s, "# Test images only (03-installer IN-06"));
    try testing.expect(has(s, "\n[Seat:*]\nautologin-user=tester\nautologin-user-timeout=30\n"));
}

test "test doctor unit: once stage 2 is done, before the logins, its lines on the console" {
    // 03-installer IN-06, 09-testing MX-17: the options cell has no SSH.
    const u = doctor_unit;
    try testing.expect(std.mem.startsWith(u8, u, "# Test images only (03-installer IN-06"));
    try testing.expect(has(u, "\n[Unit]\n"));
    try testing.expect(has(u, "\nAfter=zethro-setup.service\n"));
    try testing.expect(has(u, "\nBefore=getty.target serial-getty@ttyS0.service\n"));
    try testing.expect(has(u, "\nConditionPathExists=/var/lib/zethro/setup.done\n"));
    try testing.expect(has(u, "\n[Service]\nType=oneshot\nExecStart=/usr/sbin/zethro-doctor\n"));
    // A warning exits 2 (09 sec. 5); the cell reads the lines and forbids FAIL.
    try testing.expect(has(u, "\nSuccessExitStatus=2\n"));
    // console-line: written to the console itself, blocking, so a reset loses no queued line.
    try testing.expect(has(u, "\nStandardOutput=tty\nStandardError=tty\nTTYPath=/dev/ttyS0\n"));
    try testing.expect(std.mem.endsWith(u8, u, "\n[Install]\nWantedBy=multi-user.target\n"));
}

test "test sudoers entry: stage 2, the doctor, the audit, the repository, test images only" {
    const s = sudoers;
    try testing.expect(std.mem.startsWith(u8, s, "# "));
    // 09-testing MX-09: apt-get update of the zethro source alone, every argument fixed; sudoers
    // takes `:` and `=` in an argument escaped.
    // 09-testing MX-10: zethro-update without an argument, and with --undo.
    const line = "\ntester ALL=(root) NOPASSWD: /usr/sbin/zethro-setup, " ++
        "/usr/sbin/zethro-doctor, /usr/sbin/lynis, /usr/sbin/zethro-update \"\", " ++
        "/usr/sbin/zethro-update --undo, /usr/bin/apt-get -o " ++
        "Dir\\:\\:Etc\\:\\:SourceList\\=/etc/apt/sources.list.d/zethro.sources -o " ++
        "Dir\\:\\:Etc\\:\\:SourceParts\\=- update\n";
    try testing.expect(std.mem.endsWith(u8, s, line));
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, s, "NOPASSWD"));
}
