// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `site_css.zig` (08-pipeline WS-07), kept apart so each file stays within
//! STANDARD CS-04.

const std = @import("std");
const css = @import("site_css.zig");

const testing = std.testing;

test "the dark variant by default, the light one by preference, fonts by name only" {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try css.write(&out.writer);
    const t = out.written();
    try testing.expect(std.mem.indexOf(u8, t, "--bg: #15121F;") != null);
    try testing.expect(std.mem.indexOf(u8, t, "@media (prefers-color-scheme: light)") != null);
    try testing.expect(std.mem.indexOf(u8, t, "--bg: #F5F3FA;") != null);
    try testing.expect(std.mem.indexOf(u8, t, "\"Inter\", sans-serif") != null);
    try testing.expect(std.mem.indexOf(u8, t, "@font-face") == null);
    try testing.expect(std.mem.indexOf(u8, t, "url(") == null);
}
