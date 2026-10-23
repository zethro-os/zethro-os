// SPDX-License-Identifier: BSD-2-Clause
//! Hello from Zig (05-shell-tools DV-01). Build it with `make hello-zig`, which runs
//! `zig build-exe hello.zig`, then run `./hello-zig`. The greeting goes to standard error,
//! where `std.debug.print` writes.

const std = @import("std");

pub fn main() void {
    std.debug.print("Hello from Zig\n", .{});
}
