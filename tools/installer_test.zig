// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `installer.zig` (03-installer IN-09 to IN-11), kept
//! apart so each file stays within STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const mod = @import("installer.zig");
const Asked = mod.Asked;
const KeyError = mod.KeyError;
const Source = mod.Source;
const audit = mod.audit;
const comment = mod.comment;
const ecdsa = mod.ecdsa;
const main = mod.main;
const max_key_line = mod.max_key_line;
const parseKey = mod.parseKey;
const preseedNames = mod.preseedNames;
const protocol = mod.protocol;
const questions = mod.questions;
const report = mod.report;
const scrub = mod.scrub;
const six = mod.six;
const sixQuestion = mod.sixQuestion;
const sshkey = mod.sshkey;
const writeKey = mod.writeKey;

const testing = std.testing;

/// Comptime text repetition for test inputs (the `**` operator is gone in Zig 0.17).
fn repeat(comptime s: []const u8, comptime n: usize) *const [s.len * n]u8 {
    const text = comptime blk: {
        @setEvalBranchQuota(n * s.len + 1000);
        var out: [s.len * n]u8 = undefined;
        for (0..n) |i| @memcpy(out[i * s.len ..][0..s.len], s);
        break :blk out;
    };
    return &text;
}

const pub32: [32]u8 = @splat(7);
const point256 = [_]u8{4} ++ @as([64]u8, @splat(9));

const ed25519_key =
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDspKOONs+2wA4/zM2kCj+iNgQApNJvbj0TabkYI" ++
    "x2qO";
const ecdsa256_key =
    "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBGCM" ++
    "E2Hl7ul1Fx0B6khU10TI66DtOyKpVGPmfSZ1gV8Qr4JklonvsTBdES2H4PItJTjOOM0niogcpRff" ++
    "WWGHLqE=";
const ecdsa384_key =
    "ecdsa-sha2-nistp384 AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBJpP" ++
    "f95W5Ln6qgO97fVtwnn0U3SueW3ZHOZrk/PqCdxbzScnwKL6LRP85iZ412Pv9pCwwgfmlnjrS8b/" ++
    "aO/56e8s7DdvDhB+OG9HCsx5FuenbMUZ8XHoSBeGUwBe0juEXw==";
const ecdsa521_key =
    "ecdsa-sha2-nistp521 AAAAE2VjZHNhLXNoYTItbmlzdHA1MjEAAAAIbmlzdHA1MjEAAACFBAHW" ++
    "zvIkykR73RPFT4wULzlC4q3wT6HngL8lFjKFzZWp63eTOiHS8RwSfCRsmFCH3bPostTeZa1pdpOJ" ++
    "vYBCnpnCBgFWx3aQPaPWqms9FHdiP7ZrWpQAbCyp2CyJM9+QAcZdnVq9ZXM4xkzpfm7yRssyyEzh" ++
    "9XJf7NJiB9b/yVXpnKzlkg==";
const rsa2048_key =
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDJenb1InsNSL+ZoaOHS0s1hMcdfx43SgKkwvLD" ++
    "QCw+PRdx77gbfL687Clz5YzjhhfLUVIBWMlnwm6GCQMx/L54qr4xqI93b+KxMvCUsG7uGecSUt2s" ++
    "E+R1kF3QfRIM3gnafzH5CjLcC9IjUVajjfOYhcbxwbzb+oWfaQgsTYV/XiroE4PET4xzUlIW14sf" ++
    "aYHBU2NWhMFaIJB7Lzh7z+Di7bTt3jV2Udtld4CzFoOveuRsdjUhBZxbBom6np3scdAnRlE8KmkU" ++
    "ovGyv2LaBLTP01noabT8AY3iJfWM9jjRb4sfR4SsEbnMlyLKH+ciH6pgXj6w2gc+UxuyxIk/ogzJ";
const rsa1024_key =
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAAAgQCSguzxtOARN8njzXkkSCh9xY3OqMYfwFrg3iFu" ++
    "K+uPN9XS/2iYYb63BHwl8rY41vpUTMls63UN0mfeLC7DTGsjw1CRrgazAE5UtCiJewUSjgA5vPhr" ++
    "/27STO/xyeEu/CKp+gUhE3XatMtBZNObZdTcJLCC/y8bUoCMFixDaHlkyQ==";

/// The line `sshkey` writes for `input`, or its error.
fn accepted(input: []const u8) ![]u8 {
    var buf: [max_key_line]u8 = undefined;
    const key = try parseKey(&buf, input);
    var out: Io.Writer.Allocating = .init(testing.allocator);
    errdefer out.deinit();
    try writeKey(&out.writer, key);
    return out.toOwnedSlice();
}

fn expectAccepted(want: []const u8, input: []const u8) !void {
    const got = try accepted(input);
    defer testing.allocator.free(got);
    try testing.expectEqualStrings(want, got);
}

/// An OpenSSH key blob from its fields, Base64-encoded behind `kind`, for keys no tool on
/// the build machine makes (security keys) and for broken ones.
fn synthetic(kind: []const u8, fields: []const []const u8) ![]u8 {
    var blob: std.ArrayList(u8) = .empty;
    defer blob.deinit(testing.allocator);
    for (fields) |f| {
        var len: [4]u8 = undefined;
        std.mem.writeInt(u32, &len, @intCast(f.len), .big);
        try blob.appendSlice(testing.allocator, &len);
        try blob.appendSlice(testing.allocator, f);
    }
    const enc = std.base64.standard.Encoder;
    const line = try testing.allocator.alloc(u8, kind.len + 1 + enc.calcSize(blob.items.len));
    @memcpy(line[0..kind.len], kind);
    line[kind.len] = ' ';
    _ = enc.encode(line[kind.len + 1 ..], blob.items);
    return line;
}

test "sshkey accepts the keys OpenSSH makes and writes them back as given" {
    for ([_][]const u8{ ed25519_key, ecdsa256_key, ecdsa384_key, ecdsa521_key, rsa2048_key }) |k| {
        const with_comment = try std.mem.concat(testing.allocator, u8, &.{ k, " geo@orbi" });
        defer testing.allocator.free(with_comment);
        const want = try std.mem.concat(testing.allocator, u8, &.{ k, " geo@orbi\n" });
        defer testing.allocator.free(want);
        try expectAccepted(want, with_comment);
        const bare = try std.mem.concat(testing.allocator, u8, &.{ k, "\n" });
        defer testing.allocator.free(bare);
        try expectAccepted(bare, k);
    }
}

test "sshkey: one trailing newline, spaces between fields; a comment off the list is dropped" {
    try expectAccepted(ed25519_key ++ " geo@orbi\n", ed25519_key ++ " geo@orbi\r\n");
    try expectAccepted(ed25519_key ++ "\n", "ssh-ed25519  \t" ++ ed25519_key[12..] ++ "  ");
    try expectAccepted(ed25519_key ++ "\n", ed25519_key ++ " Geo's laptop");
    try expectAccepted(ed25519_key ++ "\n", ed25519_key ++ " a;rm -rf");
    try expectAccepted(ed25519_key ++ "\n", ed25519_key ++ " " ++ repeat("x", 101));
    try expectAccepted(
        ed25519_key ++ " " ++ repeat("x", 100) ++ "\n",
        ed25519_key ++ " " ++ repeat("x", 100),
    );
}

test "sshkey accepts security keys built field by field" {
    const sk = try synthetic("sk-ssh-ed25519@openssh.com", &.{
        "sk-ssh-ed25519@openssh.com", &pub32, "ssh:",
    });
    defer testing.allocator.free(sk);
    const got = try accepted(sk);
    defer testing.allocator.free(got);
    try testing.expect(std.mem.startsWith(u8, got, "sk-ssh-ed25519@openssh.com AAAA"));
    const ske = try synthetic("sk-ecdsa-sha2-nistp256@openssh.com", &.{
        "sk-ecdsa-sha2-nistp256@openssh.com", "nistp256", &point256, "ssh:",
    });
    defer testing.allocator.free(ske);
    const got2 = try accepted(ske);
    defer testing.allocator.free(got2);
    try testing.expectEqualStrings(ske, got2[0 .. got2.len - 1]);
    try testing.expect(std.mem.endsWith(u8, got2, "\n"));
}

test "sshkey refuses what is not one public key of an allowed type" {
    var buf: [max_key_line]u8 = undefined;
    const refused = [_]struct { KeyError, []const u8 }{
        .{ error.UnknownType, "" },
        .{ error.UnknownType, "ssh-dss AAAAB3NzaC1kc3MAAACBAP" },
        .{ error.UnknownType, "command=\"/bin/sh\" " ++ ed25519_key },
        .{ error.UnknownType, "https://github.com/geo.keys" },
        .{ error.BadBase64, "ssh-ed25519" },
        .{ error.BadBase64, "ssh-ed25519 AAAA!AAA" },
        .{ error.BadBase64, ed25519_key[0 .. ed25519_key.len - 1] },
        .{ error.NotOneLine, ed25519_key ++ "\n" ++ ed25519_key },
        .{ error.NotOneLine, ed25519_key ++ " \x1b[2J" },
        .{ error.NotOneLine, ed25519_key ++ " caf\xc3\xa9" },
        .{ error.WeakRsa, rsa1024_key },
        // A valid Ed25519 key under the RSA name: the blob names its own type.
        .{ error.BadBlob, "ssh-rsa " ++ ed25519_key[12..] },
        .{ error.BadBlob, "ecdsa-sha2-nistp384 " ++ ecdsa256_key[20..] },
    };
    for (refused) |r| try testing.expectError(r[0], parseKey(&buf, r[1]));
    const long = "ssh-ed25519 " ++ repeat("A", max_key_line);
    try testing.expectError(error.TooLong, parseKey(&buf, long));
}

test "sshkey refuses broken blobs: short, long, trailing bytes, bad points" {
    var buf: [max_key_line]u8 = undefined;
    const cases = [_]struct { []const u8, []const []const u8 }{
        .{ "ssh-ed25519", &.{ "ssh-ed25519", pub32[0..31] } },
        .{ "ssh-ed25519", &.{ "ssh-ed25519", &pub32, "x" } },
        .{ "ssh-ed25519", &.{"ssh-ed25519"} },
        .{ "ecdsa-sha2-nistp256", &.{ "ecdsa-sha2-nistp256", "nistp384", &point256 } },
        .{ "ecdsa-sha2-nistp256", &.{ "ecdsa-sha2-nistp256", "nistp256", point256[0..64] } },
        .{
            "ecdsa-sha2-nistp256",
            &.{ "ecdsa-sha2-nistp256", "nistp256", &([_]u8{2} ++ point256[1..].*) },
        },
        .{ "sk-ssh-ed25519@openssh.com", &.{ "sk-ssh-ed25519@openssh.com", &pub32, "" } },
        .{ "sk-ssh-ed25519@openssh.com", &.{ "sk-ssh-ed25519@openssh.com", &pub32 } },
    };
    for (cases) |c| {
        const line = try synthetic(c[0], c[1]);
        defer testing.allocator.free(line);
        try testing.expectError(error.BadBlob, parseKey(&buf, line));
    }
    // A length field that runs past the end.
    const cut = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA==";
    try testing.expectError(error.BadBlob, parseKey(&buf, cut));
}

test "the six questions by debconf name (03-installer sec. 2)" {
    const named = [_]struct { u8, []const u8 }{
        .{ 1, "localechooser/languagelist" },        .{ 1, "localechooser/shortlist" },
        .{ 1, "localechooser/countrylist/Europe" },  .{ 1, "time/zone" },
        .{ 2, "keyboard-configuration/xkb-keymap" }, .{ 3, "passwd/user-fullname" },
        .{ 3, "passwd/username" },                   .{ 3, "passwd/user-password-again" },
        .{ 4, "zethro/encrypt" },                    .{ 4, "partman-crypto/passphrase" },
        .{ 4, "partman-crypto/weak_passphrase" },    .{ 5, "partman-auto/select_disk" },
        .{ 6, "zethro/ssh-key" },                    .{ 6, "zethro/ssh-key-invalid" },
    };
    for (named) |n| try testing.expectEqual(@as(?u8, n[0]), sixQuestion(n[1]));
    const others = [_][]const u8{
        "partman-auto/init_automatically_partition", "netcfg/get_nameservers",
        "localechooser/countrylist",                 "grub-installer/choose_bootdev",
        "partman-crypto/confirm",                    "time/zones",
    };
    for (others) |o| try testing.expectEqual(@as(?u8, null), sixQuestion(o));
}

test "preseed names: the second field of each line; comments and blanks skipped" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const names = try preseedNames(arena.allocator(),
        \\# Network: host name preset.
        \\d-i netcfg/get_hostname string zethro
        \\
        \\grub-pc grub2/linux_cmdline string console=ttyS0,115200n8
        \\d-i  partman/confirm  boolean true
        \\d-i pkgsel/include string curl \
        \\  nano
        \\
    );
    try testing.expect(names.contains("netcfg/get_hostname"));
    try testing.expect(names.contains("grub2/linux_cmdline"));
    try testing.expect(names.contains("partman/confirm"));
    try testing.expect(names.contains("pkgsel/include"));
    try testing.expectEqual(@as(u32, 4), names.count());
}

const syslog_sample =
    \\Oct 23 13:22:01 main-menu[310]: INFO: Menu item 'localechooser' selected
    \\Oct 23 13:22:01 debconf: --> INPUT critical localechooser/languagelist
    \\Oct 23 13:22:01 debconf: <-- 30 question skipped
    \\Oct 23 13:22:02 debconf: --> INPUT medium localechooser/preferred-locale
    \\Oct 23 13:22:05 debconf: --> INPUT high netcfg/get_hostname
    \\Oct 23 13:22:05 debconf: --> INPUT critical netcfg/get_nameservers
    \\Oct 23 13:22:06 debconf: --> INPUT critical passwd/username
    \\Oct 23 13:29:58 debconf: --> SET partman-crypto/passphrase s3cret-test-value
    \\Oct 23 13:30:28 debconf: --> GET partman-crypto/passphrase
    \\Oct 23 13:30:28 debconf: <-- 0 s3cret-test-value
    \\Oct 23 13:30:28 debconf: --> INPUT critical partman-crypto/passphrase
    \\Oct 23 13:30:29 debconf: --> INPUT high mystery/question
    \\Oct 23 13:30:30 debconf: --> INPUT critical passwd/username
    \\Oct 23 13:31:47 preseed: running preseed command preseed/late_command
    \\
;

test "audit: high and critical once each, in order, with the source of the answer" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const product = try preseedNames(a, "d-i netcfg/get_hostname string zethro\n");
    const test_names = try preseedNames(a,
        \\d-i netcfg/get_hostname string zethro
        \\d-i netcfg/get_nameservers string
        \\d-i passwd/username string tester
        \\
    );
    const asked = try audit(a, syslog_sample, &product, &test_names);
    try testing.expectEqual(@as(usize, 6), asked.len);
    try testing.expectEqualStrings("localechooser/languagelist", asked[0].name);
    try testing.expectEqual(Source{ .question = 1 }, asked[0].source);
    try testing.expectEqualStrings("netcfg/get_hostname", asked[1].name);
    try testing.expectEqualStrings("high", asked[1].priority);
    try testing.expectEqual(Source.product, asked[1].source);
    try testing.expectEqual(Source.testing, asked[2].source);
    // A question of the six stays one of the six when the test preseed also answers it.
    try testing.expectEqual(Source{ .question = 3 }, asked[3].source);
    try testing.expectEqual(Source{ .question = 4 }, asked[4].source);
    try testing.expectEqualStrings("mystery/question", asked[5].name);
    try testing.expectEqual(Source.none, asked[5].source);
}

test "report: one line per question, the summary, false on a question without a source" {
    const asked = [_]Asked{
        .{ .priority = "high", .name = "netcfg/get_hostname", .source = .product },
        .{ .priority = "critical", .name = "zethro/encrypt", .source = .{ .question = 4 } },
        .{ .priority = "critical", .name = "netcfg/get_nameservers", .source = .testing },
    };
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try testing.expect(try report(&out.writer, &asked));
    try testing.expectEqualStrings(
        \\zethro-di: question high netcfg/get_hostname: product
        \\zethro-di: question critical zethro/encrypt: question 4
        \\zethro-di: question critical netcfg/get_nameservers: test
        \\zethro-di: questions: 3 high or critical: 1 product, 1 of the six, 1 test, 0 none
        \\
    , out.written());
    var bad: Io.Writer.Allocating = .init(testing.allocator);
    defer bad.deinit();
    const missing = [_]Asked{.{ .priority = "high", .name = "mystery/question", .source = .none }};
    try testing.expect(!try report(&bad.writer, &missing));
    try testing.expect(std.mem.indexOf(u8, bad.written(), "mystery/question: none\n") != null);
}

test "scrub keeps every line but the debconf protocol, so no answer is left" {
    var out: Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try scrub(&out.writer, syslog_sample);
    try testing.expectEqualStrings(
        \\Oct 23 13:22:01 main-menu[310]: INFO: Menu item 'localechooser' selected
        \\Oct 23 13:31:47 preseed: running preseed command preseed/late_command
        \\
    , out.written());
    try testing.expect(std.mem.indexOf(u8, out.written(), "s3cret") == null);
}

test "the templates define the questions of the six that are Zethro's own" {
    const templates = @embedFile("zethro_templates");
    for ([_][]const u8{ "zethro/encrypt", "zethro/ssh-key", "zethro/ssh-key-invalid" }) |t| {
        const line = try std.mem.concat(testing.allocator, u8, &.{ "Template: ", t, "\n" });
        defer testing.allocator.free(line);
        try testing.expect(std.mem.indexOf(u8, templates, line) != null);
        try testing.expect(sixQuestion(t) != null);
    }
    for (templates) |c| try testing.expect(c == '\n' or (c >= 0x20 and c <= 0x7e));
}

test "the overlays leave GRUB's boot device to the product, which takes the disk of /boot" {
    // 03-installer IN-15: the audit of IN-10 sees a device question the product leaves open.
    for ([_][]const u8{ @embedFile("preseed_test"), @embedFile("preseed_screens") }) |o|
        try testing.expect(std.mem.indexOf(u8, o, "grub-installer/bootdev") == null);
    const encrypt = @embedFile("preseed_encrypt");
    try testing.expect(std.mem.indexOf(u8, encrypt, "cp /cdrom/preseed/bootdev.sh " ++
        "/lib/partman/finish.d/30zethro_bootdev\n") != null);
    const b = @embedFile("preseed_bootdev");
    for ([_][]const u8{
        "[ -d /sys/firmware/efi ] && exit 0\n",
        "$2 == \"/target/boot\" { print $1 }' /proc/mounts",
        "/sys/class/block/",
        "db_set grub-installer/bootdev \"/dev/$disk\"\n",
        "db_fset grub-installer/bootdev seen true\n",
    }) |want| if (std.mem.indexOf(u8, b, want) == null) {
        std.debug.print("missing: {s}\n", .{want});
        return error.Missing;
    };
    // The disk's name by allow-list before it reaches debconf.
    try testing.expect(std.mem.indexOf(u8, b, "'' | *[!a-z0-9]*) exit 0 ;;") != null);
}

test "the security options: a multiselect of substituted choices, no default (IN-14)" {
    const templates = @embedFile("zethro_templates");
    const at = std.mem.indexOf(u8, templates, "Template: zethro/options\n").?;
    const end = std.mem.indexOfPos(u8, templates, at, "\n\n") orelse templates.len;
    const stanza = templates[at..end];
    try testing.expect(std.mem.indexOf(u8, stanza, "\nType: multiselect\n") != null);
    try testing.expect(std.mem.indexOf(u8, stanza, "\nChoices-C: ${CHOICES}\n") != null);
    try testing.expect(std.mem.indexOf(u8, stanza, "\nChoices: ${DESCRIPTIONS}\n") != null);
    try testing.expect(std.mem.indexOf(u8, stanza, "\nDefault:") == null);
    // IN-14: asked at partitioning; the chosen options' packages through pkgsel/include, so
    // Debian's package selection installs them from the image; no apt-install, no mount.
    const script = @embedFile("preseed_options");
    try testing.expect(std.mem.indexOf(u8, script, "db_input low zethro/options") != null);
    try testing.expect(std.mem.indexOf(u8, script, "db_set pkgsel/include") != null);
    try testing.expect(std.mem.indexOf(u8, script, "apt-install") == null);
    try testing.expect(std.mem.indexOf(u8, script, "mount") == null);
    // The edition by allow-list, and the file written only in the late command's mode.
    try testing.expect(std.mem.indexOf(u8, script, "\tdesktop | server) edition=$2 ;;") != null);
    try testing.expect(std.mem.indexOf(u8, script, "write)") != null);
    // Asked at priority low by the expert entry alone, so it is none of the six.
    try testing.expect(sixQuestion("zethro/options") == null);
}

test "the expert entry leaves partitioning to the user (03 IN-08, D10.8)" {
    const encrypt = @embedFile("preseed_encrypt");
    // At priority low: the hook of IN-15 first, then no question 4, no method, the menu open.
    const order = [_][]const u8{
        "cp /cdrom/preseed/bootdev.sh /lib/partman/finish.d/30zethro_bootdev\n",
        "db_get debconf/priority\n",
        "if [ \"$RET\" = low ]; then\n",
        "db_fset partman/choose_partition seen false\n",
        "exit 0\n",
        "db_input critical zethro/encrypt",
    };
    var at: usize = 0;
    for (order) |want| {
        const i = std.mem.indexOfPos(u8, encrypt, at, want) orelse {
            std.debug.print("missing in order: {s}\n", .{want});
            return error.Missing;
        };
        at = i + want.len;
    }
}
