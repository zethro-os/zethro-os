// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `expect.zig` (09-testing sec. 3), kept
//! apart so each file stays within STANDARD CS-04.

const std = @import("std");
const Io = std.Io;
const mod = @import("expect.zig");
const Check = mod.Check;
const Matcher = mod.Matcher;
const ParseError = mod.ParseError;
const Spec = mod.Spec;
const default_timeout_s = mod.default_timeout_s;
const lines = mod.lines;
const max_directives = mod.max_directives;
const max_file_bytes = mod.max_file_bytes;
const max_text = mod.max_text;
const parse = mod.parse;
const expand = mod.expand;
const answersDue = mod.answersDue;

const testing = std.testing;

test {
    _ = lines;
}

/// Comptime text repetition for test inputs (the `**` operator is gone in Zig 0.17).
fn repeat(comptime s: []const u8, comptime n: usize) *const [s.len * n]u8 {
    const text = comptime blk: {
        @setEvalBranchQuota(n + 1000);
        var out: [s.len * n]u8 = undefined;
        for (0..n) |i| @memcpy(out[i * s.len ..][0..s.len], s);
        break :blk out;
    };
    return &text;
}

fn parseOk(text: []const u8) !Spec {
    var line_no: usize = 0;
    return parse(testing.allocator, text, &line_no);
}

fn expectParseError(want: ParseError, want_line: usize, text: []const u8) !void {
    var line_no: usize = 0;
    try testing.expectError(want, parse(testing.allocator, text, &line_no));
    try testing.expectEqual(want_line, line_no);
}

test "parse reads every directive in order" {
    const s = try parseOk(
        \\# comment
        \\timeout 300
        \\expect BdsDxe: loading Boot
        \\forbid Kernel panic
        \\allow failed to load optional
        \\
        \\end login:
        \\ssh doctor
        \\expect ok  R-NET-02
    );
    defer s.deinit(testing.allocator);
    try testing.expectEqual(@as(u32, 300), s.timeout_s);
    try testing.expect(s.ends);
    try testing.expectEqual(@as(usize, 2), s.console.len);
    try testing.expectEqualStrings("BdsDxe: loading Boot", s.console[0]);
    try testing.expectEqualStrings("login:", s.console[1]);
    try testing.expectEqual(@as(usize, 1), s.phases.len);
    try testing.expectEqual(Check.doctor, s.phases[0].ssh.check);
    try testing.expectEqualStrings("ok  R-NET-02", s.phases[0].ssh.expects[0]);
    try testing.expectEqualStrings("Kernel panic", s.forbids[0]);
    try testing.expectEqualStrings("failed to load optional", s.allows[0]);
}

test "parse defaults: 60 s, no end, no SSH phase" {
    const s = try parseOk("expect a\n");
    defer s.deinit(testing.allocator);
    try testing.expectEqual(@as(u32, default_timeout_s), s.timeout_s);
    try testing.expect(!s.ends);
    try testing.expect(!s.has(null));
    try testing.expectEqual(@as(usize, 0), s.phases.len);
}

test "parse refuses what the format does not allow" {
    try expectParseError(error.UnknownDirective, 2, "expect a\nexpects b\n");
    try expectParseError(error.BadText, 1, "expect \x1b[0m\n");
    try expectParseError(error.BadText, 1, "expect a\r\n");
    try expectParseError(error.BadText, 1, "forbid\n");
    try expectParseError(error.BadTimeout, 1, "timeout 0\n");
    try expectParseError(error.BadTimeout, 1, "timeout 3601\n");
    try expectParseError(error.BadTimeout, 1, "timeout ten\n");
    try expectParseError(error.Misplaced, 2, "end a\nend b\n");
    try expectParseError(error.Misplaced, 2, "end a\nexpect b\n");
    try expectParseError(error.Misplaced, 1, "ssh doctor\n");
    try expectParseError(error.Misplaced, 1, "screendump login\n");
    try expectParseError(error.Misplaced, 3, "end a\nscreendump x\nexpect b\n");
    try expectParseError(error.BadName, 2, "end a\nscreendump ../x\n");
    try expectParseError(error.BadName, 2, "end a\nscreendump Login\n");
    try expectParseError(error.BadName, 2, "end a\nscreendump\n");
    try expectParseError(error.BadName, 2, "end a\nsendkey meta_l-l-x-y\n");
    try expectParseError(error.Misplaced, 1, "sendkey ret\n");
    try expectParseError(error.Misplaced, 1, "sleep 5\n");
    try expectParseError(error.BadSleep, 2, "end a\nsleep 0\n");
    try expectParseError(error.BadSleep, 2, "end a\nsleep 601\n");
    try expectParseError(error.BadSleep, 2, "end a\nsleep ten\n");
    try expectParseError(error.BadName, 2, "end a\nscreendump " ++ repeat("a", 33) ++ "\n");
    try expectParseError(error.UnknownCheck, 2, "end a\nssh rm -rf /\n");
    try expectParseError(error.UnknownCheck, 2, "end a\nssh\n");
}

test "parse enforces the size limits" {
    const long = "expect " ++ repeat("x", max_text + 1);
    try expectParseError(error.BadText, 1, long);
    const many = repeat("allow a\n", max_directives + 1);
    try expectParseError(error.TooManyDirectives, max_directives + 1, many);
    var line_no: usize = 0;
    const huge = repeat("#", max_file_bytes + 1);
    try testing.expectError(error.TooLarge, parse(testing.allocator, huge, &line_no));
}

test "matcher takes expectations in order, one per line" {
    const s = try parseOk("expect one\nend two\n");
    defer s.deinit(testing.allocator);
    var m = Matcher.console(&s);
    try testing.expectEqualStrings("one", m.pending().?);
    try testing.expect(m.feed("two first") == null);
    try testing.expect(m.feed("one and two") == null);
    try testing.expect(!m.done());
    try testing.expect(m.feed("two") == null);
    try testing.expect(m.done());
    try testing.expect(m.pending() == null);
}

test "matcher applies built-in and file forbids, and allow exempts" {
    const s = try parseOk("forbid Kernel panic\nallow failed to start optional\nexpect x\n");
    defer s.deinit(testing.allocator);
    var m = Matcher.console(&s);
    try testing.expectEqualStrings("error:", m.feed("grub error: no such device").?);
    try testing.expectEqualStrings("Kernel panic", m.feed("Kernel panic - not syncing").?);
    try testing.expect(m.feed("unit failed to start optional thing") == null);
    try testing.expect(m.feed("Error: capitalised is not the built-in") == null);
}

test "reboot: a second console phase with its own allows; forbids for the whole run" {
    const text = "allow first only\nexpect a\nend login:\nssh stage\nexpect server\n" ++
        "reboot\nallow second only\nunlock Please unlock\nexpect b\nend login:\n" ++
        "ssh doctor\nexpect ok\nforbid FAIL\n";
    const s = try parseOk(text);
    defer s.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 3), s.phases.len);
    const b = s.phases[1].reboot;
    try testing.expectEqual(@as(usize, 3), b.console.len);
    try testing.expectEqualStrings("Please unlock", b.console[0]);
    try testing.expectEqual(@as(usize, 1), b.answers.len);
    try testing.expectEqualStrings("second only", b.allows[0]);
    try testing.expectEqual(@as(usize, 1), s.allows.len);
    try testing.expectEqualStrings("FAIL", s.forbids[0]);
    try testing.expect(s.hasUnlock());
    // One reboot only, after end, with its own end before the next SSH phase.
    try expectParseError(error.Misplaced, 1, "reboot\n");
    try expectParseError(error.Misplaced, 3, "end a\nreboot\nssh doctor\n");
    try expectParseError(error.Misplaced, 4, "end a\nreboot\nend b\nreboot\n");
}

test "follow: a console phase without a reset after keys chose an entry (MX-20)" {
    const text = "expect menu\nend menu\nsendkey down\nsendkey ret\nfollow\nallow one\n" ++
        "expect install\nend login:\nssh doctor\nexpect ok\nreboot\nallow two\nexpect b\n" ++
        "end login:\nssh doctor\nexpect ok\n";
    const s = try parseOk(text);
    defer s.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 6), s.phases.len);
    const f = s.phases[2].reboot;
    try testing.expect(!f.reset);
    try testing.expectEqual(@as(usize, 2), f.console.len);
    try testing.expectEqualStrings("one", f.allows[0]);
    const r = s.phases[4].reboot;
    try testing.expect(r.reset);
    try testing.expectEqualStrings("two", r.allows[0]);
    // Only after the first end, once, never inside a block, never after a reboot.
    try expectParseError(error.Misplaced, 1, "follow\n");
    try expectParseError(error.Misplaced, 4, "end a\nfollow\nend b\nfollow\n");
    try expectParseError(error.Misplaced, 3, "end a\nfollow\nssh doctor\n");
    try expectParseError(error.Misplaced, 5, "end a\nreboot\nend b\nssh doctor\nfollow\n");
}

test "expand: include puts a part's lines in place; a part includes nothing" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(testing.io, "parts");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "parts/login.part", .data = "end login:\n" });
    const deep: std.Io.Dir.WriteFileOptions = .{
        .sub_path = "parts/deep.part",
        .data = "include login\n",
    };
    try tmp.dir.writeFile(testing.io, deep);
    const gpa, const io, const dir = .{ testing.allocator, testing.io, tmp.dir };
    const out = try expand(gpa, io, dir, "timeout 60\ninclude login\nssh stage\n");
    defer testing.allocator.free(out);
    try testing.expectEqualStrings("timeout 60\nend login:\n\nssh stage\n", out);
    try testing.expectError(error.NestedInclude, expand(gpa, io, dir, "include deep\n"));
    try testing.expectError(error.BadName, expand(gpa, io, dir, "include ../x\n"));
    try testing.expectError(error.FileNotFound, expand(gpa, io, dir, "include none\n"));
}

test "parse reads the setup, stage and repository checks" {
    const r = try parseOk("end login:\nssh repo\nexpect zethro InRelease\n");
    defer r.deinit(testing.allocator);
    try testing.expectEqual(Check.repo, r.phases[0].ssh.check);
    const u = try parseOk("end login:\nssh update\nexpect x\nssh undo\nexpect y\nssh versions\n");
    defer u.deinit(testing.allocator);
    try testing.expectEqual(Check.update, u.phases[0].ssh.check);
    try testing.expectEqual(Check.undo, u.phases[1].ssh.check);
    try testing.expectEqual(Check.versions, u.phases[2].ssh.check);
    const s = try parseOk("end login:\nssh setup\nexpect zethro-setup: no change\n");
    defer s.deinit(testing.allocator);
    try testing.expectEqual(Check.setup, s.phases[0].ssh.check);
    const t = try parseOk("end login:\nssh stage\nexpect server\n");
    defer t.deinit(testing.allocator);
    try testing.expectEqual(Check.stage, t.phases[0].ssh.check);
}

test "sleep: seconds between phases, for a screen silent on the serial line (MX-16)" {
    const s = try parseOk(
        \\end boot:
        \\sendkey e
        \\sleep 60
        \\screendump language
        \\sleep 600
    );
    defer s.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 4), s.phases.len);
    try testing.expectEqual(@as(u16, 60), s.phases[1].sleep);
    try testing.expectEqual(@as(u16, 600), s.phases[3].sleep);
}

test "parse reads SSH phases and screenshots in the order written (09-testing sec. 3)" {
    const s = try parseOk(
        \\end login:
        \\ssh greeter
        \\expect greeter: up
        \\screendump login
        \\ssh session
        \\expect session: x11 tester
        \\screendump desktop-1
        \\sendkey meta_l-l
        \\ssh doctor
        \\expect ok   R-BASE-03
        \\expect zethro-doctor:
    );
    defer s.deinit(testing.allocator);
    try testing.expect(s.has(null));
    try testing.expectEqual(@as(usize, 6), s.phases.len);
    try testing.expectEqualStrings("meta_l-l", s.phases[4].sendkey);
    try testing.expectEqual(Check.greeter, s.phases[0].ssh.check);
    try testing.expectEqualStrings("greeter: up", s.phases[0].ssh.expects[0]);
    try testing.expectEqualStrings("login", s.phases[1].screendump);
    try testing.expectEqual(Check.session, s.phases[2].ssh.check);
    try testing.expectEqualStrings("desktop-1", s.phases[3].screendump);
    try testing.expectEqual(@as(usize, 2), s.phases[5].ssh.expects.len);
}

test "matcher SSH phase uses its own expectations" {
    const s = try parseOk("end login:\nssh doctor\nexpect ok  R-SEC-05\n");
    defer s.deinit(testing.allocator);
    var m = Matcher.phase(&s, s.phases[0].ssh.expects);
    try testing.expect(m.feed("ok  R-SEC-05 listeners: ssh") == null);
    try testing.expect(m.done());
}

test "unlock is a console expectation that types the passphrase (09-testing sec. 3)" {
    const s = try parseOk(
        \\expect reboot: Restarting system
        \\unlock Please unlock disk
        \\expect zethro-setup: apt: applied
        \\unlock Please unlock disk
        \\end login:
    );
    defer s.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 5), s.console.len);
    try testing.expectEqualStrings("Please unlock disk", s.console[1]);
    try testing.expectEqual(@as(usize, 2), s.answers.len);
    try testing.expectEqual(@as(usize, 1), s.answers[0].at);
    try testing.expectEqual(@as(usize, 3), s.answers[1].at);
    try testing.expect(s.answers[0].reply == null);
    try testing.expect(s.hasUnlock());
    const plain = try parseOk("end login:\n");
    defer plain.deinit(testing.allocator);
    try testing.expect(!plain.hasUnlock());
    try expectParseError(error.Misplaced, 2, "end login:\nunlock Please unlock disk\n");
    try expectParseError(error.BadText, 1, "unlock\n");
}

test "answersDue: one input for each console line met and not yet answered" {
    const answers = [_]mod.Answer{ .{ .at = 1 }, .{ .at = 3, .reply = "2" } };
    try testing.expectEqual(@as(usize, 0), answersDue(&answers, 1, 0));
    try testing.expectEqual(@as(usize, 1), answersDue(&answers, 2, 0));
    try testing.expectEqual(@as(usize, 0), answersDue(&answers, 3, 1));
    try testing.expectEqual(@as(usize, 1), answersDue(&answers, 4, 1));
    try testing.expectEqual(@as(usize, 2), answersDue(&answers, 5, 0));
    try testing.expectEqual(@as(usize, 0), answersDue(&answers, 5, 2));
}

test "parse: an answer waits for its prompt and carries its reply (MX-20)" {
    var line: usize = 0;
    const text = "end menu\nfollow\nexpect Disks\nanswer Prompt: => 14\n" ++
        "answer Continue =>\nunlock passphrase:\nend login:\n";
    const s = try mod.parse(testing.allocator, text, &line);
    defer s.deinit(testing.allocator);
    const b = s.phases[0].reboot;
    try testing.expectEqualStrings("Prompt:", b.console[1]);
    try testing.expectEqual(@as(usize, 3), b.answers.len);
    try testing.expectEqualStrings("14", b.answers[0].reply.?);
    try testing.expectEqualStrings("", b.answers[1].reply.?);
    try testing.expect(b.answers[2].reply == null);
    try testing.expect(s.hasUnlock());
}

test "parse refuses an answer without its mark or with a control byte" {
    var line: usize = 0;
    const a = testing.allocator;
    try testing.expectError(error.BadText, mod.parse(a, "answer Prompt 14\n", &line));
    try testing.expectError(error.BadText, mod.parse(a, "answer P => \x01\n", &line));
    try testing.expectError(error.BadText, mod.parse(a, "answer  => 1\n", &line));
}

test "withVersion: @VERSION@ stands for the release (09-testing sec. 3, 08 RL-10)" {
    const out = try mod.withVersion(
        testing.allocator,
        "expect a @VERSION@\nexpect @VERSION@+t1\n",
        "0.9.1",
    );
    defer testing.allocator.free(out);
    try testing.expectEqualStrings("expect a 0.9.1\nexpect 0.9.1+t1\n", out);
    try testing.expectError(
        error.BadVersion,
        mod.withVersion(testing.allocator, "x", "0.9.1\nforbid"),
    );
    try testing.expectError(error.BadVersion, mod.withVersion(testing.allocator, "x", ""));
}

test "parse reads the checks keepsave and keepverify (09-testing MX-19)" {
    const u = try parseOk("end login:\nssh keepsave\nssh update\nssh keepverify\nexpect keep: \n");
    defer u.deinit(testing.allocator);
    try testing.expectEqual(Check.keepsave, u.phases[0].ssh.check);
    try testing.expectEqual(Check.keepverify, u.phases[2].ssh.check);
}
