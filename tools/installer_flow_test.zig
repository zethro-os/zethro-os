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
        "cp /cdrom/preseed/target.sh /lib/partman/finish.d/54zethro_target\n",
        "*\" zethro/custom=true \"*) custom=true ;;",
        "sh /cdrom/preseed/questions.sh \"$custom\"\n",
        "if [ \"$custom\" = true ]; then\n",
        "sh /cdrom/preseed/custom.sh \"$encrypt\"\n",
    });
    // No priority low: the custom entries ask what the plain entries ask.
    try testing.expect(std.mem.indexOf(u8, encrypt, "debconf/priority") == null);
    // disk.sh (H-38): no unit chosen, no question, no look at the free space.
    try inOrder(@embedFile("preseed_disk"), &.{
        "[ \"${1:-}\" != true ] || exit 31\n",
        "db_input critical zethro/disk",
    });
    // questions.sh (H-38): no passphrase before partman in the custom entries.
    const walk = @embedFile("preseed_questions");
    try testing.expect(std.mem.indexOf(u8, walk, "[ \"$custom\" = true ]; then return 31") != null);
    // custom.sh (H-38): the disk as it is, nothing answered for the owner: no method and no
    // disk (partman-auto's 10initial_auto would partition the whole unit, V, partman-auto
    // 177), no answer to its question, which its marker skips; the whole-unit choices gone.
    const custom = @embedFile("preseed_custom");
    try testing.expect(std.mem.indexOf(u8, custom, "biggest_free") == null);
    try testing.expect(std.mem.indexOf(u8, custom, "zethro/unattended") == null);
    try testing.expect(std.mem.indexOf(u8, custom, "db_set partman-auto/method") == null);
    try testing.expect(std.mem.indexOf(u8, custom, "db_set partman-auto/disk") == null);
    try inOrder(custom, &.{
        ": >/var/lib/partman/initial_auto\n",
        "\"$choices/50some_device\" \"$choices/60some_device_lvm\" " ++
            "\"$choices/70some_device_crypto\"\n",
        "partman-$firmware-custom-$kind.recipe",
        "cp /cdrom/preseed/prepare.sh /lib/partman/display.d/15zethro_prepare\n",
        "cp /cdrom/preseed/summary.sh /lib/partman/check.d/03zethro_summary\n",
        "cp /cdrom/preseed/cryptroot.sh /lib/partman/check.d/04zethro_cryptroot\n",
        "mv \"$crypto/do_option\" \"$crypto/do_option.debian\"\n",
        "cp /cdrom/preseed/cryptboot.sh \"$crypto/do_option\"\n",
        "cp /cdrom/preseed/cryptboot.sh /lib/partman/check.d/06zethro_boot\n",
    });
    // H-43, H-44: partitioned again after the base system, /dev bound and crypttab written
    // whole; installed by encrypt.sh for every entry, not by custom.sh.
    try testing.expect(std.mem.indexOf(u8, custom, "54zethro_target") == null);
    try inOrder(@embedFile("preseed_target"), &.{
        "rm -f /target/etc/crypttab\n",
        "[ ! -L /target/dev ]",
        "mount --bind /dev /target/dev\n",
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
    try testing.expect(std.mem.indexOf(u8, disk, "!= true ] || exit 31") != null);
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

test "the custom path: no refusal before the partitioner, the summary before the write (IN-18)" {
    const templates = @embedFile("zethro_templates");
    try testing.expect(std.mem.indexOf(u8, templates, "zethro/custom-no-space") == null);
    const summary = "Template: zethro/custom-summary\nType: boolean\n";
    try testing.expect(std.mem.indexOf(u8, templates, summary) != null);
    try testing.expect(std.mem.indexOf(u8, templates, "No existing partition is changed") != null);
    // The summary hook: every partition to be created, then the sentence, then the question;
    // a refusal returns to the menu.
    try inOrder(@embedFile("preseed_summary"), &.{
        "/sys/block/",
        "zethro/custom-summary",
        "LIST",
        "KEPT",
        "db_input high zethro/custom-summary",
        "exit 1",
    });
}

test "the encrypted root: after the summary, opened with the passphrase asked before (IN-18)" {
    try inOrder(@embedFile("preseed_cryptroot"), &.{
        "crypto_check_setup || exit 1",
        "crypto_setup no || exit 1",
        "echo lvm >\"$id/method\"",
    });
    // Nothing asks: the passphrase was asked, and seen, before anything was written.
    try testing.expect(std.mem.indexOf(u8, @embedFile("preseed_cryptroot"), "db_input") == null);
}

test "the encrypted custom layout has the volumes of the default path, in a volume group (IN-18)" {
    try inOrder(@embedFile("preseed_cryptroot"), &.{
        "crypto_setup no || exit 1",
        "partman-auto-lvm/new_vg_name",
        "partman-auto/expert_recipe_file",
        "vg_create \"$vg\"",
        "vg_lock_pvs \"$vg\"",
        "perform_recipe_by_lvm \"$vg\" \"$recipe\" || exit 1",
    });
    // The swap and `/` are volumes of the recipe, left to the volume group by the free-space pass.
    const r = @embedFile("partman_custom_crypto");
    try testing.expect(std.mem.indexOf(u8, r, "2148 2148 2148 linux-swap\n" ++
        "\t$defaultignore{ } $lvmok{ } method{ swap } format{ } .") != null);
    try testing.expect(std.mem.indexOf(u8, r, "mountpoint{ / }") != null);
    // No answer about a missing swap partition: the volume is there.
    try testing.expect(std.mem.indexOf(u8, @embedFile("preseed_custom"), "no_swap") == null);
}

test "the country step's short list: United States, Romania, Switzerland, Europe, other (H-30)" {
    const t = @embedFile("country_templates");
    const head = "\nTemplate: localechooser/shortlist/en\nType: select\n";
    try testing.expect(std.mem.indexOf(u8, t, head) != null);
    const key = "\nChoices: ";
    const at = std.mem.indexOf(u8, t, key).? + key.len;
    const end = std.mem.indexOfPos(u8, t, at, "\nDescription:").?;
    // 03 IN-25, D10.18: one line, as Debian's; cdebconf fails a select with a continuation.
    const names = t[at..end];
    try testing.expect(std.mem.indexOfScalar(u8, names, '\n') == null);
    try testing.expect(std.mem.startsWith(u8, names, "United States, Romania, Switzerland, "));
    try testing.expect(std.mem.endsWith(u8, names, ", other"));
    // Between: Europe alphabetically, none twice, none of the first three again.
    const middle = names["United States, Romania, Switzerland, ".len .. names.len - ", other".len];
    var it = std.mem.splitSequence(u8, middle, ", ");
    var prev: []const u8 = "";
    var count: usize = 0;
    while (it.next()) |name| : (count += 1) {
        try testing.expect(std.mem.lessThan(u8, prev, name));
        for ([_][]const u8{ "Romania", "Switzerland" }) |first|
            try testing.expect(!std.mem.eql(u8, name, first));
        prev = name;
    }
    try testing.expect(count >= 40);
    // The codes line has one code per name.
    const ckey = "\nChoices-C: ";
    const cat = std.mem.indexOf(u8, t, ckey).? + ckey.len;
    const cend = std.mem.indexOfPos(u8, t, cat, "\nChoices: ").?;
    try testing.expect(std.mem.indexOfScalar(u8, t[cat..cend], '\n') == null);
    const codes = std.mem.count(u8, t[cat..cend], ",") + 1;
    try testing.expectEqual(count + 4, codes);
    try testing.expect(std.mem.startsWith(u8, t[cat..], "US, RO, CH, "));
    // The image carries it and loads it before the language is asked (preseed/early_command).
    const build = @embedFile("image_build_src");
    try testing.expect(std.mem.indexOf(u8, build, "\"country.templates\"") != null);
    const files = @embedFile("imagefiles_src");
    try testing.expect(std.mem.indexOf(u8, files, "/cdrom/preseed/country.templates") != null);
}
