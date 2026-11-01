// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `why.zig` (05-shell-tools ZW-01 to ZW-04): what an argument is, the header
//! of a managed file, the citation of a packaged file, the changelog's increments, the owner
//! dpkg names, a package's list line and the ruleset's lines for a port.

const std = @import("std");
const why = @import("why.zig");

const testing = std.testing;

test "kindOf: a path, a port, a package name, anything else (ZW-04)" {
    try testing.expectEqual(why.Kind.path, why.kindOf("/etc/ssh/sshd_config.d/10-zethro.conf"));
    try testing.expectEqual(why.Kind.port, why.kindOf("22"));
    try testing.expectEqual(why.Kind.port, why.kindOf("65535"));
    try testing.expectEqual(why.Kind.package, why.kindOf("netcat-openbsd"));
    try testing.expectEqual(why.Kind.package, why.kindOf("libstdc++6"));
    const other = [_][]const u8{ "", "0", "65536", "Firefox", "a b", "etc/x", "-v", "x;rm" };
    for (other) |o| try testing.expectEqual(why.Kind.other, why.kindOf(o));
}

test "managedRule: the rule of the header of ST-03, in each comment syntax (ZW-01)" {
    const hash = "# Managed by zethro-setup; rule SS-01; edit /etc/zethro/local/10-zethro.conf" ++
        " instead\nPort 22\n";
    try testing.expectEqualStrings("SS-01", why.managedRule(hash).?);
    const xml = "<!-- Managed by zethro-setup; rule LY-01; edit /etc/zethro/local/x.xml " ++
        "instead -->\n<x/>\n";
    try testing.expectEqualStrings("LY-01", why.managedRule(xml).?);
    try testing.expect(why.managedRule("# SPDX-License-Identifier: Apache-2.0\n") == null);
    // Only the first line carries it.
    try testing.expect(why.managedRule("x\n# Managed by zethro-setup; rule A; edit y\n") == null);
}

test "citation: the first comment line after the SPDX line (ZW-01)" {
    const unit =
        \\# SPDX-License-Identifier: Apache-2.0
        \\# 03-installer ST-08: stage 2 on the first boot, before the login prompts.
        \\# A second line of the header.
        \\[Unit]
        \\
    ;
    try testing.expectEqualStrings(
        "03-installer ST-08: stage 2 on the first boot, before the login prompts.",
        why.citation(unit).?,
    );
    const zig = "// SPDX-License-Identifier: Apache-2.0\n//! 05 DV-01: hello in Zig.\n";
    try testing.expectEqualStrings("05 DV-01: hello in Zig.", why.citation(zig).?);
    try testing.expect(why.citation("\x7fELF\x02\x01") == null);
    try testing.expect(why.citation("# SPDX-License-Identifier: Apache-2.0\nx = 1\n") == null);
}

test "increments: the first entry of the package changelog (08 RP-08)" {
    const log =
        \\zethro-setup (1.0.1) zethro; urgency=medium
        \\
        \\  * D10.5, D10.6
        \\
        \\ -- Geo <zethro.nest@gmail.com>  Sat, 31 Oct 2026 00:00:00 +0000
        \\
        \\zethro-setup (1.0.0) zethro; urgency=medium
        \\
        \\  * D10.1, D10.2, D10.3, D10.4
        \\
    ;
    try testing.expectEqualStrings("D10.5, D10.6", why.increments(log).?);
    try testing.expect(why.increments("") == null);
}

test "owner: the package of dpkg-query -S, past a diversion's lines (ZW-01)" {
    try testing.expectEqualStrings(
        "openssh-server",
        why.owner("openssh-server: /etc/ssh/sshd_config\n").?,
    );
    try testing.expectEqualStrings("base-files", why.owner(
        "diversion by zethro-setup from: /etc/os-release\n" ++
            "diversion by zethro-setup to: /etc/os-release.debian\n" ++
            "base-files: /etc/os-release\n",
    ).?);
    try testing.expectEqualStrings("libc6", why.owner("libc6, libc6-dev: /usr/lib\n").?);
    try testing.expect(why.owner("") == null);
}

test "listLine: a package's line in the lists, with its reason (ZW-02)" {
    const lists = [_][2][]const u8{
        .{ "server.list", "# SPDX\nnetcat-openbsd  # PK-12 R-NET-02 nc\nnmap  # PK-12\n" },
        .{ "desktop.list", "include server.list\nfirefox-esr  # PK-18 R-DESK-02\n" },
    };
    const hit = why.listLine(&lists, "netcat-openbsd").?;
    try testing.expectEqualStrings("server.list", hit.list);
    try testing.expectEqualStrings("PK-12 R-NET-02 nc", hit.reason);
    try testing.expectEqualStrings("desktop.list", why.listLine(&lists, "firefox-esr").?.list);
    try testing.expect(why.listLine(&lists, "netcat") == null);
    try testing.expect(why.listLine(&lists, "include") == null);
}

const ruleset =
    \\# Managed by zethro-setup; rule R-SEC-01; edit /etc/zethro/local/zethro.nft instead
    \\table inet zethro {
    \\    # 06-network SS-01: SSH; emptied by the strict profile (07-security HD-16).
    \\    chain ssh {
    \\        tcp dport 22 accept
    \\    }
    \\    # FW-01: the administrator's lines, e.g.
    \\    # add rule inet zethro local tcp dport 80 accept
    \\    chain input {
    \\        # 06 NP-01: DHCPv6 replies.
    \\        ip6 saddr fe80::/10 udp sport 547 udp dport 546 accept
    \\        udp dport { 5353, 546 } drop
    \\    }
    \\}
    \\
;

test "portRules: the accepting lines for a port, with the nearest comment (ZW-03)" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const ssh = try why.portRules(a.allocator(), ruleset, 22);
    try testing.expectEqual(@as(usize, 1), ssh.len);
    try testing.expectEqualStrings("tcp dport 22 accept", ssh[0].line);
    try testing.expectEqualStrings(
        "06-network SS-01: SSH; emptied by the strict profile (07-security HD-16).",
        ssh[0].comment.?,
    );
    const dhcp = try why.portRules(a.allocator(), ruleset, 546);
    try testing.expectEqual(@as(usize, 1), dhcp.len);
    try testing.expectEqualStrings("06 NP-01: DHCPv6 replies.", dhcp[0].comment.?);
    // A commented example and a dropping set open nothing.
    try testing.expectEqual(@as(usize, 0), (try why.portRules(a.allocator(), ruleset, 80)).len);
    try testing.expectEqual(@as(usize, 0), (try why.portRules(a.allocator(), ruleset, 5353)).len);
    const local = "add rule inet zethro local tcp dport { 80, 443 } accept\n";
    try testing.expectEqual(@as(usize, 1), (try why.portRules(a.allocator(), local, 443)).len);
}

test "answer lines: managed, packaged, not Zethro's (ZW-01, ZW-02)" {
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    try why.writeManaged(&w.writer, "/etc/x.conf", "SS-01", "1.0.1", "D10.5, D10.6");
    try why.writePackaged(&w.writer, .{
        .path = "/usr/sbin/zethro-doctor",
        .citation = null,
        .package = "zethro-doctor",
        .version = "1.0.1",
        .increments = "D10.5, D10.6",
    });
    try why.writeNot(&w.writer, "openssh-server");
    try testing.expectEqualStrings(
        \\/etc/x.conf: written by zethro-setup 1.0.1, rule SS-01
        \\  increments D10.5, D10.6
        \\/usr/sbin/zethro-doctor: no header
        \\  package zethro-doctor 1.0.1, increments D10.5, D10.6
        \\not a Zethro line: openssh-server
        \\
    , w.written());
}

test "shown: the files of ST-18 shown as they are, without a header (ZW-01)" {
    try testing.expectEqualStrings("ST-18", why.shown("/etc/issue").?);
    try testing.expectEqualStrings("ST-18", why.shown("/etc/motd.d/zethro").?);
    try testing.expect(why.shown("/etc/motd") == null);
}

test "citation: past the copyright line of D10.8 (ZW-01)" {
    const text = "# SPDX-License-Identifier: Apache-2.0\n# Copyright 2026 George Vasilache " ++
        "<george@zethro.pro>\n# 03-installer ST-08: stage 2.\n[Unit]\n";
    try testing.expectEqualStrings("03-installer ST-08: stage 2.", why.citation(text).?);
}

test "chapterNumber: the number a citation begins with (ZW-06)" {
    try testing.expectEqualStrings("03", why.chapterNumber("03-installer ST-08: stage 2.").?);
    try testing.expectEqualStrings("06", why.chapterNumber("06 NP-01: DHCPv6 replies.").?);
    for ([_][]const u8{ "", "3-x", "ST-08", "123-x", "05: x", "ab-cd" }) |c|
        try testing.expect(why.chapterNumber(c) == null);
}

test "chapterFile: the installed chapter of a number (ZW-06)" {
    const names = [_][]const u8{ "02-base.md", "03-installer.md", "03-notes.txt", "13-x.md" };
    try testing.expectEqualStrings("03-installer.md", why.chapterFile(&names, "03").?);
    try testing.expectEqualStrings("02-base.md", why.chapterFile(&names, "02").?);
    try testing.expect(why.chapterFile(&names, "01") == null);
    try testing.expect(why.chapterFile(&names, "1") == null);
}

test "definesRule: a table line that begins with the rule (ZW-06)" {
    const chapter = "## 2\n\n| ID | Rule |\n|---|---|\n| SS-01 | SSH on port 22. |\n" ++
        "| SS-02 | See SS-01. |\n";
    try testing.expect(why.definesRule(chapter, "SS-01"));
    try testing.expect(why.definesRule(chapter, "SS-02"));
    try testing.expect(!why.definesRule(chapter, "SS-0"));
    try testing.expect(!why.definesRule("x | SS-03 | y\n", "SS-03"));
    try testing.expect(!why.definesRule(chapter, ""));
}

test "writeChapter: the last line of a Zethro answer (ZW-06)" {
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    try why.writeChapter(&w.writer, "03-installer.md");
    try testing.expectEqualStrings(
        "  chapter /usr/share/doc/zethro/spec/03-installer.md\n",
        w.written(),
    );
}
