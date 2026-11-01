// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `checkText` of `lint.zig` for R-DOC-01's two lines and the manual pages'
//! last sections (05 DV-03), kept apart so `lint.zig` stays within STANDARD CS-04.

const std = @import("std");
const lint = @import("lint.zig");

const testing = std.testing;
const checkText = lint.checkText;

const Fixture = struct {
    arena: std.heap.ArenaAllocator,
    report: lint.Report,

    fn init(f: *Fixture) void {
        f.arena = .init(testing.allocator);
        f.report = .{ .arena = f.arena.allocator() };
    }

    fn rules(f: *Fixture) []const u8 {
        var out: std.ArrayList(u8) = .empty;
        for (f.report.items.items) |i| {
            out.print(f.arena.allocator(), "{s}:{d} ", .{ i.rule, i.line }) catch @panic("oom");
        }
        return out.items;
    }
};

test "checkText: the SPDX line and the copyright line on code and configuration only" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    const c = "Copyright 2026 George Vasilache <george@zethro.pro>";
    const zig = "// SPDX-License-Identifier: Apache-2.0\n// " ++ c ++ "\n";
    try checkText(&f.report, "a.zig", .zig, zig);
    const list = "# SPDX-License-Identifier: Apache-2.0\n# " ++ c ++ "\n";
    try checkText(&f.report, "a.list", .list, list);
    try checkText(
        &f.report,
        "a.sh",
        .shell,
        "#!/bin/sh\n# SPDX-License-Identifier: Apache-2.0\n# " ++ c ++ "\n",
    );
    try checkText(&f.report, "a.md", .markdown, "# Title\n");
    // An XML file carries the lines as comments; a manual page as groff's.
    try checkText(
        &f.report,
        "a.xml",
        .config,
        "<!-- SPDX-License-Identifier: Apache-2.0 -->\n<!-- " ++ c ++ " -->\n",
    );
    try checkText(&f.report, "b.zig", .zig, "const std = @import(\"std\");\n");
    try checkText(&f.report, "b.toml", .config, "# SPDX-License-Identifier: MIT\n# " ++ c ++ "\n");
    try checkText(&f.report, "b.xml", .config, "<!-- SPDX-License-Identifier: MIT -->\n");
    // The licence before D10.3 is no longer the project's.
    try checkText(&f.report, "c.zig", .zig, "// SPDX-License-Identifier: BSD-2-Clause\n");
    // D10.8: the copyright line follows the SPDX line.
    try checkText(&f.report, "d.zig", .zig, "// SPDX-License-Identifier: Apache-2.0\n//! x\n");
    try checkText(&f.report, "b.sh", .shell, "#!/bin/sh\n# SPDX-License-Identifier: Apache-2.0\n");
    const want = "R-DOC-01:1 R-DOC-01:1 R-DOC-01:1 R-DOC-01:1 R-DOC-01:2 R-DOC-01:3 ";
    try testing.expectEqualStrings(want, f.rules());
}

test "checkText: a manual page ends with AUTHOR, then COPYRIGHT (05 DV-03)" {
    var f: Fixture = undefined;
    f.init();
    defer f.arena.deinit();
    const head = ".\\\" SPDX-License-Identifier: Apache-2.0\n.\\\" Copyright 2026 George " ++
        "Vasilache <george@zethro.pro>\n.TH X 1\n.SH NAME\nx\n";
    const tail = ".SH AUTHOR\nWritten by George Vasilache <george@zethro.pro>.\n" ++
        ".SH COPYRIGHT\nCopyright 2026 George Vasilache. Apache License 2.0.\n";
    try checkText(&f.report, "conf/man/x.1", .config, head ++ tail);
    try checkText(&f.report, "conf/man/y.8", .config, head);
    try testing.expectEqualStrings("DV-03:1 ", f.rules());
}
