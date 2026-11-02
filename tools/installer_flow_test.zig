// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Tests of the installer's scripts of D10.10 (03-installer IN-14, IN-17 to IN-21): question
//! 5, the order of the questions, the custom partitioning entries and their guard, the title.
//! Kept apart from `installer_test.zig` so each file stays within STANDARD CS-04.

const std = @import("std");

const testing = std.testing;

fn inOrder(text: []const u8, order: []const []const u8) !void {
    var at: usize = 0;
    for (order) |want| {
        const i = std.mem.indexOfPos(u8, text, at, want) orelse {
            std.debug.print("missing in order: {s}\n", .{want});
            return error.Missing;
        };
        at = i + want.len;
    }
}

test "question 5: the units of zethro-di, one whole unit for partman-auto (03 IN-17)" {
    const disk = @embedFile("preseed_disk");
    try inOrder(disk, &.{
        "/tmp/zethro-di disks",
        "db_subst zethro/disk CHOICES \"$codes\"\n",
        "db_subst zethro/disk DESCRIPTIONS \"$descs\"\n",
        "db_input critical zethro/disk",
        "db_set partman-auto/disk \"$disk\"\n",
    });
    // No unit: the reason, and partman stops; the answer only from the listed units.
    try testing.expect(std.mem.indexOf(u8, disk, "db_input critical zethro/no-disk") != null);
    try testing.expect(std.mem.indexOf(u8, disk, "case \", $codes, \" in") != null);
    // Neither of partman's own questions of the disk is answered or asked any more.
    const encrypt = @embedFile("preseed_encrypt");
    for ([_][]const u8{ encrypt, disk }) |text| {
        try testing.expect(std.mem.indexOf(u8, text, "init_automatically_partition") == null);
        try testing.expect(std.mem.indexOf(u8, text, "select_disk") == null);
    }
    const templates = @embedFile("zethro_templates");
    const at = std.mem.indexOf(u8, templates, "Template: zethro/disk\n").?;
    const end = std.mem.indexOfPos(u8, templates, at, "\n\n") orelse templates.len;
    const stanza = templates[at..end];
    try testing.expect(std.mem.indexOf(u8, stanza, "\nType: select\n") != null);
    try testing.expect(std.mem.indexOf(u8, stanza, "\nChoices-C: ${CHOICES}\n") != null);
    try testing.expect(std.mem.indexOf(u8, stanza, "\nChoices: ${DESCRIPTIONS}\n") != null);
    // The one line under the title (decision of the project owner, D10.10).
    const line = "\n Choose the drive for Zethro OS. The whole drive will be used. Nothing is\n" ++
        " written until the last question.";
    try testing.expect(std.mem.indexOf(u8, stanza, line) != null);
    // IN-06: the test overlay answers question 5 with the cells' first disk.
    const t = @embedFile("preseed_test");
    try testing.expect(std.mem.indexOf(u8, t, "d-i zethro/disk string /dev/vda\n") != null);
    try testing.expect(std.mem.indexOf(u8, t, "partman-auto/disk") == null);
}

test "nothing written before the last question: 4, 5, the passphrase, 6 (03 IN-21)" {
    // questions.sh walks the four steps; encrypt.sh sets the method only after the walk.
    try inOrder(@embedFile("preseed_questions"), &.{
        "db_input critical zethro/encrypt",
        "sh /cdrom/preseed/disk.sh \"$custom\"",
        "sh /cdrom/preseed/passphrase.sh",
        "sh /cdrom/preseed/sshkey.sh ask",
    });
    try inOrder(@embedFile("preseed_encrypt"), &.{
        "sh /cdrom/preseed/questions.sh \"$custom\"\n",
        "db_set partman-auto/method \"$method\"\n",
    });
    const pass = @embedFile("preseed_passphrase");
    try inOrder(pass, &.{
        "db_input critical partman-crypto/passphrase ||",
        "db_input critical partman-crypto/passphrase-again ||",
        "db_fset partman-crypto/passphrase seen true",
    });
    // The passphrase checked as partman-crypto checks it, then left answered and seen.
    for ([_][]const u8{
        "partman-crypto/passphrase-empty",
        "partman-crypto/passphrase-mismatch",
        "partman-crypto/weak_passphrase",
        "-lt 8",
    }) |want| try testing.expect(std.mem.indexOf(u8, pass, want) != null);
    // Question 6 asked before partman and written by the late command.
    const key = @embedFile("preseed_sshkey");
    try testing.expect(std.mem.indexOf(u8, key, "\task)") != null);
    try testing.expect(std.mem.indexOf(u8, key, "\twrite)") != null);
}

test "the custom partitioning entries: partman's menu in place of question 5 (03 IN-18)" {
    const encrypt = @embedFile("preseed_encrypt");
    try inOrder(encrypt, &.{
        "cp /cdrom/preseed/bootdev.sh /lib/partman/finish.d/30zethro_bootdev\n",
        "*\" zethro/custom=true \"*) custom=true ;;",
        "sh /cdrom/preseed/questions.sh \"$custom\"\n",
        "if [ \"$custom\" = true ]; then\n",
        "sh /cdrom/preseed/custom.sh \"$encrypt\"\n",
    });
    // No priority low: the custom entries ask what the plain entries ask.
    try testing.expect(std.mem.indexOf(u8, encrypt, "debconf/priority") == null);
    // disk.sh: the first unit, no question, in the custom entries.
    try inOrder(@embedFile("preseed_disk"), &.{
        "if [ \"${1:-}\" = true ]; then\n",
        "db_set partman-auto/disk \"$first\"\n",
        "db_input critical zethro/disk",
    });
    try inOrder(@embedFile("preseed_custom"), &.{
        "db_set partman-auto/method regular\n",
        "partman-$firmware-custom-$kind.recipe",
        "cp /cdrom/preseed/prepare.sh /lib/partman/display.d/15zethro_prepare\n",
        "mv \"$crypto/do_option\" \"$crypto/do_option.debian\"\n",
        "cp /cdrom/preseed/cryptboot.sh \"$crypto/do_option\"\n",
        "cp /cdrom/preseed/cryptboot.sh /lib/partman/check.d/06zethro_boot\n",
        "db_fset partman/choose_partition seen false\n",
    });
    // The guard: a partition for encryption and no /boot is refused before the passphrase.
    try inOrder(@embedFile("preseed_cryptboot"), &.{
        "/boot",
        "db_input critical zethro/crypto-no-boot",
        "exec /lib/partman/choose_partition/35crypto/do_option.debian",
    });
    const prepare = @embedFile("preseed_prepare");
    try testing.expect(std.mem.indexOf(u8, prepare, "crypto_prepare_method") != null);
    const templates = @embedFile("zethro_templates");
    try testing.expect(std.mem.indexOf(u8, templates, "Template: zethro/crypto-no-boot\n") != null);
    // IN-14: no entry asks the security options; a preseeded answer is taken.
    const options = @embedFile("preseed_options");
    try testing.expect(std.mem.indexOf(u8, options, "db_input") == null);
    try testing.expect(std.mem.indexOf(u8, options, "db_get zethro/options") != null);
}

test "the main menu's title names Zethro OS (03 IN-19)" {
    const t = @embedFile("title_templates");
    try testing.expect(std.mem.startsWith(u8, t, "Template: debian-installer/main-menu-title\n"));
    const title = "\nDescription: Zethro OS installer main menu\n";
    try testing.expect(std.mem.indexOf(u8, t, title) != null);
    try testing.expect(std.mem.indexOf(u8, t, "Debian") == null);
}

test "Go Back in Zethro's questions returns to the question before (03 IN-22)" {
    const walk = @embedFile("preseed_questions");
    // 30 back, 31 asked nothing, 0 answered; the walk goes back on 30 and over a skipped step.
    try inOrder(walk, &.{ "run \"$i\" || rc=$?", "30) dir=-1", "31)", "0) dir=1" });
    try testing.expect(std.mem.indexOf(u8, walk, "exit 10") == null);
    // After Go Back a step's questions are asked again, though answered before.
    const redo = "[ \"$dir\" = 1 ] || again \"$i\"";
    try inOrder(walk, &.{ "again()", "db_fset \"$n\" seen false", redo });
    // Each script that asks leaves with 30 when the person went back, not on to partman.
    for ([_][]const u8{
        @embedFile("preseed_disk"),
        @embedFile("preseed_passphrase"),
        @embedFile("preseed_sshkey"),
    }) |script| try testing.expect(std.mem.indexOf(u8, script, "exit 30") != null);
    // A step that asked nothing says so, so the walk can pass over it going back.
    const disk = @embedFile("preseed_disk");
    try inOrder(disk, &.{ "if [ \"${1:-}\" = true ]; then", "exit 31" });
    try inOrder(walk, &.{ "3)", "return 31" });
}

test "the last screen names the firmware's boot order when the drive is not the first (03 IN-23)" {
    const templates = @embedFile("zethro_templates");
    const at = std.mem.indexOf(u8, templates, "Template: zethro/firmware-order\n").?;
    const end = std.mem.indexOfPos(u8, templates, at, "\n\n") orelse templates.len;
    const stanza = templates[at..end];
    try testing.expect(std.mem.indexOf(u8, stanza, "\nType: note\n") != null);
    try testing.expect(std.mem.indexOf(u8, stanza, "firmware setup utility") != null);
    const note = @embedFile("preseed_lastnote");
    try inOrder(note, &.{
        "/proc/mounts",
        "/tmp/zethro-di disks",
        "[ \"$first\" != \"$disk\" ] || exit 0",
        "db_input critical zethro/firmware-order",
    });
}
