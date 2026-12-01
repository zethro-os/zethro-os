// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The fixed commands an `ssh` phase of the matrix runs in the guest (09-testing sec. 3 and
//! 5). ssh joins a command into one string for the guest's shell, so each is a constant and
//! never holds data (SC-05).

const std = @import("std");
const expect = @import("expect.zig");

/// The fixed remote command of a check. ssh joins it into one string for the guest's shell,
/// so it is a constant and never holds data (SC-05).
pub fn command(check: expect.Check) []const []const u8 {
    return switch (check) {
        // 09-testing sec. 5: stage 2 again, then the doctor, both through the test entry.
        .doctor => &.{
            "sudo", "-n", sbin_setup, "&&", "sudo", "-n", "/usr/sbin/zethro-doctor", "--full",
        },
        .stage => &stage_files,
        // IN-06: the one command the test sudoers entry allows; every word is fixed.
        .setup => &(stage_files ++ .{ "&&", "sudo", "-n", sbin_setup }),
        .greeter => &.{greeter_wait},
        .session => &.{session_wait},
        .locked => &.{locked_wait},
        .terminal => &.{comptime session_env ++ theme_line ++ terminal},
        .files => &.{comptime session_env ++ open("thunar", "thunar", "files")},
        .settings => &.{comptime session_env ++ settings},
        .light => &.{session_env ++ light},
        .lynis => &.{lynis_audit},
        // 09-testing MX-10: the two commands the test sudoers entry names.
        .update => &.{ "sudo", "-n", "/usr/sbin/zethro-update" },
        .undo => &.{ "sudo", "-n", "/usr/sbin/zethro-update", "--undo" },
        .versions => &.{versions_list},
        .keepsave => &.{keep_save},
        .keepverify => &.{keep_verify},
        // MX-20: the check is the host's (`layout.zig`); nothing runs in the guest.
        .layout => &.{"true"},
        // MX-20: the swap of the installed system, listed (IN-18).
        .swap => &.{"cat /proc/swaps"},
        // H-43: the volumes of crypttab, and its names or fstab's mount points seen twice.
        .tables => &.{tables_count},
        .why => &.{why_files},
        // 09-testing MX-09: the arguments the test sudoers entry names, word for word.
        .repo => &.{
            "sudo",                                                        "-n",
            "/usr/bin/apt-get",                                            "-o",
            "Dir::Etc::SourceList=/etc/apt/sources.list.d/zethro.sources", "-o",
            "Dir::Etc::SourceParts=-",                                     "update",
            "&&",                                                          "apt-cache",
            "policy",                                                      "zethro-keyring",
        },
    };
}

/// H-43: one line per encrypted volume in crypttab, one per mount point in fstab.
const tables_count = "awk '$1 !~ /^#/ && NF { k = FILENAME (FILENAME ~ /fstab/ ? $2 : $1); " ++
    "n[k]++; c[FILENAME]++ } END { r = 0; for (k in n) if (n[k] > 1) r++; " ++
    "print \"tables:\", c[\"/etc/crypttab\"] + 0, \"volumes,\", r, \"repeated\" }' " ++
    "/etc/crypttab /etc/fstab";

/// 05-shell-tools ZW-01: `zethro why` for each file a package `zethro-*` ships and each file
/// stage 2 wrote (its header, or the two shown as they are, ST-18) that the test user reads;
/// one that answers `not a Zethro line` is named and fails the check.
const why_files = "{ for p in $(dpkg-query -W -f '${Package}\\n' 'zethro-*'); " ++
    "do dpkg -L \"$p\"; done; " ++
    "grep -rIls 'Managed by zethro-setup; rule' /etc /usr/local; " ++
    "echo /etc/issue; echo /etc/motd.d/zethro; } | sort -u | { n=0; b=0; " ++
    "while read -r f; do [ -f \"$f\" ] || continue; n=$((n + 1)); " ++
    "zethro why \"$f\" >/dev/null || { echo \"why: unanswered $f\"; b=$((b + 1)); }; done; " ++
    "echo \"why: $n files, $b unanswered\"; [ \"$b\" = 0 ]; }";

/// 09-testing sec. 3: up to 240 s for LightDM's greeter session, looked for each second, then
/// 5 s to draw it.
const greeter_wait = "for i in $(seq 240); do " ++
    "if loginctl list-sessions --no-legend | grep -q ' greeter '; then " ++
    "sleep 5; echo 'greeter: up'; exit 0; fi; sleep 1; done; exit 1";

/// 09-testing sec. 3: up to 30 s, LightDM's autologin delay (03-installer IN-06), for the test
/// user's graphical session on seat0, looked for each second, then 60 s idle (04 sec. 4).
const session_wait = "for i in $(seq 30); do " ++
    "for s in $(loginctl list-sessions --no-legend | awk '$3 == \"tester\" && $4 == \"seat0\" " ++
    "{ print $1 }'); do t=$(loginctl show-session $s -p Type --value); " ++
    "if [ \"$t\" = x11 ]; then sleep 60; echo \"session: $t tester\"; exit 0; fi; done; " ++
    "sleep 1; done; exit 1";

/// 09-testing MX-04: Lynis through the test entry, judged in the guest from its screen, as
/// its report file is root's and the test user may not read it: the hardening index, and
/// each warning of the Warnings section whose ID `tests/lynis-accepted.list` does not name.
const lynis_audit = "sudo -n /usr/sbin/lynis audit system --quick --no-colors 2>&1 | " ++
    "awk -v ok='" ++ accepted(@embedFile("lynis_accepted")) ++ "' " ++
    "'/Hardening index/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/) { h = $i; break } } " ++
    "/^ *Warnings \\(/ { w = 1; next } /^ *Suggestions \\(/ { w = 0 } " ++
    "w && match($0, /\\[[A-Z]+-[0-9]+\\]/) { id = substr($0, RSTART + 1, RLENGTH - 2); " ++
    "if (index(ok, \" \" id \" \") == 0) { print \"lynis: warning \" id \" not accepted\"; " ++
    "bad = 1 } } " ++
    "END { print \"lynis: index \" h; if (h < 80 || bad) exit 1 }'";

/// The test IDs of an accepted list, each between spaces; a line that is neither a comment,
/// blank nor `ID  # reason` with an ID of capitals, a dash and digits is a compile error.
fn accepted(comptime list: []const u8) []const u8 {
    comptime {
        @setEvalBranchQuota(100_000);
        var out: []const u8 = " ";
        var lines = std.mem.splitScalar(u8, list, '\n');
        while (lines.next()) |line| {
            if (line.len == 0 or line[0] == '#') continue;
            const id = std.mem.sliceTo(line, ' ');
            const dash = std.mem.indexOfScalar(u8, id, '-') orelse
                @compileError("no ID: " ++ line);
            for (id[0..dash]) |ch| if (!std.ascii.isUpper(ch))
                @compileError("bad ID: " ++ line);
            for (id[dash + 1 ..]) |ch| if (!std.ascii.isDigit(ch))
                @compileError("bad ID: " ++ line);
            if (!std.mem.startsWith(u8, line[id.len..], "  # "))
                @compileError("no reason: " ++ line);
            out = out ++ id ++ " ";
        }
        return out;
    }
}

/// 09-testing MX-10: each installed `zethro-*` package with its version and `installed`, so
/// a version never matches a longer one, then the release file.
const versions_list = "dpkg-query -W -f '${db:Status-Abbrev} ${Package} ${Version}\\n' " ++
    "'zethro-*' | " ++
    "awk '$1 == \"ii\" { print $1, $2, $3, \"installed\" }' && " ++
    "echo \"release $(cat /etc/zethro/release 2>/dev/null || echo none)\"";

/// 09-testing MX-19: the paths whose content the owner set or the firewall holds: the answers of
/// the install (host name, the options, the test user's key), every file under the local
/// directory and the firewall's files; those that exist, sorted.
const keep_paths = "{ for f in /etc/hostname /etc/zethro/options $HOME/.ssh/authorized_keys " ++
    "/etc/nftables.conf; do [ -f \"$f\" ] && echo \"$f\"; done; " ++
    "find /etc/zethro/local /etc/nftables.d -type f 2>/dev/null; } | sort";

/// MX-19: the paths and their SHA-256 digests into the test user's home, no sudo.
const keep_save = keep_paths ++ " > $HOME/keep.list && " ++
    "xargs sha256sum < $HOME/keep.list > $HOME/keep.sha && " ++
    "[ -s $HOME/keep.sha ] && echo \"keep: saved $(wc -l < $HOME/keep.sha) files\"";

/// MX-19: the same paths, so a file added or removed shows, and their digests, so a file changed
/// does; an empty list fails.
const keep_verify = keep_paths ++ " | diff - $HOME/keep.list && " ++
    "sha256sum -c --quiet $HOME/keep.sha && [ -s $HOME/keep.sha ] && " ++
    "echo \"keep: unchanged $(wc -l < $HOME/keep.sha) files\"";

const stage_files = [_][]const u8{ "cat", "/etc/zethro/edition", "/etc/zethro/stage" };
const sbin_setup = "/usr/sbin/zethro-setup";

/// 09-testing sec. 3: the test user's binding of Super+L, then up to 60 s for LightDM's
/// greeter beside the session on seat0, the sign that light-locker has handed the screen to
/// it, then 5 s for the greeter to draw. loginctl pads its columns to the longest value, so
/// the rows are matched by field.
const locked_wait = "export DISPLAY=:0 XAUTHORITY=$HOME/.Xauthority " ++
    "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus; " ++
    "echo \"super-l: $(xfconf-query -c xfce4-keyboard-shortcuts " ++
    "-p '/commands/custom/<Super>l')\"; " ++
    "for i in $(seq 12); do loginctl list-sessions --no-legend | " ++
    "awk '$4 == \"seat0\" && $3 == \"tester\" { t = 1 } " ++
    "$4 == \"seat0\" && $6 == \"greeter\" { g = 1 } END { exit !(t && g) }' && " ++
    "{ sleep 5; echo 'screen: locked'; exit 0; }; sleep 5; done; exit 1";

/// The test user's graphical session, for a command run over SSH.
const session_env = "export DISPLAY=:0 XAUTHORITY=$HOME/.Xauthority " ++
    "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus; ";

/// The GTK theme in use (04 TH-04).
const theme_line = "echo \"theme: $(xfconf-query -c xsettings -p /Net/ThemeName)\"; ";

/// 09-testing sec. 3: closes the applications of the screens, starts `program` in the
/// session, waits up to 20 s for a process of the name `comm`, then 3 s for its window to draw.
/// Processes are found by name (`-x`, the kernel's 15 characters), never by command line, which
/// would match the shell running this very command (E, D03.2).
fn open(
    comptime program: []const u8,
    comptime comm: []const u8,
    comptime label: []const u8,
) []const u8 {
    return "pkill -u tester -ix xfce4-terminal; pkill -u tester -ix thunar; " ++
        "pkill -u tester -ix xfce4-settings-; sleep 1; " ++
        "setsid " ++ program ++ " >/dev/null 2>&1 </dev/null & " ++
        "for i in $(seq 20); do if pgrep -u tester -ix " ++ comm ++ " >/dev/null; then " ++
        "sleep 3; echo '" ++ label ++ ": open'; exit 0; fi; sleep 1; done; exit 1";
}

const terminal = open("xfce4-terminal", "xfce4-terminal", "terminal");
/// The settings manager's process name is its first 15 characters.
const settings = open("xfce4-settings-manager", "xfce4-settings-", "settings");

/// LK-05: the light variant by its one setting; the open window takes it in place.
const light = "xfconf-query -c xsettings -p /Net/ThemeName -s Zethro-Light && sleep 3 && " ++
    theme_line ++ "exit 0";

const testing = std.testing;

test "command: the audit runs Lynis through the test entry and judges it in the guest" {
    const cmd = command(.lynis);
    try testing.expectEqual(@as(usize, 1), cmd.len);
    const c = cmd[0];
    try testing.expect(std.mem.startsWith(u8, c, "sudo -n /usr/sbin/lynis audit system --quick "));
    try testing.expect(std.mem.indexOf(u8, c, "Hardening index") != null);
    try testing.expect(std.mem.indexOf(u8, c, "h < 80") != null);
    try testing.expect(std.mem.indexOf(u8, c, "lynis: index ") != null);
    try testing.expect(std.mem.indexOf(u8, c, "not accepted") != null);
}

test "accepted: the IDs of the list, refused when one is not a Lynis test ID" {
    try testing.expectEqualStrings(" KRNL-5830 AUTH-9230 ", comptime accepted(
        "# header\nKRNL-5830  # a reason\n\nAUTH-9230  # another\n",
    ));
}

test "command: fixed commands per check" {
    // 09-testing sec. 5: stage 2 again, then the doctor, both as root through the test entry.
    // D10.12: with --full, which builds the examples (R-TOOL-04).
    const doctor = [_][]const u8{
        "sudo",   "-n", "/usr/sbin/zethro-setup", "&&", "sudo", "-n", "/usr/sbin/zethro-doctor",
        "--full",
    };
    try testing.expectEqualSlices([]const u8, &doctor, command(.doctor));
    const stage = command(.stage);
    const files = [_][]const u8{ "cat", "/etc/zethro/edition", "/etc/zethro/stage" };
    try testing.expectEqualSlices([]const u8, &files, stage);
    // 09-testing sec. 2: the stage files, then stage 2 again through the test sudoers entry.
    const setup = command(.setup);
    try testing.expectEqualSlices([]const u8, stage, setup[0..3]);
    try testing.expectEqualSlices([]const u8, &.{ "&&", "sudo", "-n", sbin_setup }, setup[3..]);
}

test "command: the update, the undo and the versions of the update cell (09-testing MX-10)" {
    const update = [_][]const u8{ "sudo", "-n", "/usr/sbin/zethro-update" };
    try testing.expectEqualSlices([]const u8, &update, command(.update));
    const undo = [_][]const u8{ "sudo", "-n", "/usr/sbin/zethro-update", "--undo" };
    try testing.expectEqualSlices([]const u8, &undo, command(.undo));
    const versions = command(.versions);
    try testing.expectEqual(@as(usize, 1), versions.len);
    try testing.expect(std.mem.indexOf(u8, versions[0], "sudo") == null);
    // Each package with its version and `installed`, so 0.7.0 never matches 0.7.0+t1.
    const fmt = "dpkg-query -W -f '${db:Status-Abbrev} ${Package} ${Version}\\n' 'zethro-*'";
    try testing.expect(std.mem.indexOf(u8, versions[0], fmt) != null);
    try testing.expect(std.mem.indexOf(u8, versions[0], "installed") != null);
    try testing.expect(std.mem.indexOf(u8, versions[0], "/etc/zethro/release") != null);
}

test "command: swap lists the swap of the installed system (MX-20, IN-18)" {
    try testing.expect(std.mem.indexOf(u8, command(.swap)[0], "/proc/swaps") != null);
}

test "command: tables counts crypttab's volumes and any line seen twice (H-43)" {
    const t = command(.tables)[0];
    try testing.expect(std.mem.indexOf(u8, t, "/etc/crypttab /etc/fstab") != null);
    try testing.expect(std.mem.indexOf(u8, t, "sudo") == null);
}

test "command: why asks zethro why for each file Zethro wrote (why-check)" {
    const w = command(.why);
    try testing.expectEqual(@as(usize, 1), w.len);
    for ([_][]const u8{ "dpkg -L", "Managed by zethro-setup; rule", "zethro why" }) |f|
        try testing.expect(std.mem.indexOf(u8, w[0], f) != null);
    try testing.expect(std.mem.indexOf(u8, w[0], "sudo") == null);
}

test "command: keepsave and keepverify, the owner's files before and after an upgrade (MX-19)" {
    const save = command(.keepsave);
    const verify = command(.keepverify);
    try testing.expectEqual(@as(usize, 1), save.len);
    try testing.expectEqual(@as(usize, 1), verify.len);
    // Nothing through sudo: only what the test user reads.
    try testing.expect(std.mem.indexOf(u8, save[0], "sudo") == null);
    try testing.expect(std.mem.indexOf(u8, verify[0], "sudo") == null);
    for ([_][]const u8{ "/etc/hostname", "/etc/zethro/local", "/etc/nftables.d", "sha256sum" }) |f|
        try testing.expect(std.mem.indexOf(u8, save[0], f) != null);
    try testing.expect(std.mem.indexOf(u8, verify[0], "sha256sum -c") != null);
    try testing.expect(std.mem.indexOf(u8, verify[0], "keep: ") != null);
}

test "command: the repository check, apt-get update of the zethro source, then the policy" {
    // 09-testing MX-09: the arguments the test sudoers entry names, word for word.
    const want = [_][]const u8{
        "sudo",                                                        "-n",
        "/usr/bin/apt-get",                                            "-o",
        "Dir::Etc::SourceList=/etc/apt/sources.list.d/zethro.sources", "-o",
        "Dir::Etc::SourceParts=-",                                     "update",
        "&&",                                                          "apt-cache",
        "policy",                                                      "zethro-keyring",
    };
    try testing.expectEqualSlices([]const u8, &want, command(.repo));
}

test "command: the greeter and session waits are fixed text without sudo" {
    for ([_]expect.Check{ .greeter, .session }) |check| {
        const argv = command(check);
        try testing.expectEqual(@as(usize, 1), argv.len);
        try testing.expect(std.mem.indexOf(u8, argv[0], "sudo") == null);
        try testing.expect(std.mem.indexOf(u8, argv[0], "loginctl list-sessions") != null);
        try testing.expect(std.mem.indexOf(u8, argv[0], "exit 1") != null);
    }
    try testing.expect(std.mem.indexOf(u8, command(.greeter)[0], "greeter: up") != null);
    const session = command(.session)[0];
    try testing.expect(std.mem.indexOf(u8, session, "tester") != null);
    // 09-testing sec. 3: looked for each second; the session within LightDM's 30 s delay.
    try testing.expect(std.mem.startsWith(u8, session, "for i in $(seq 30); do "));
    try testing.expect(std.mem.endsWith(u8, session, "sleep 1; done; exit 1"));
    const greeter = command(.greeter)[0];
    try testing.expect(std.mem.startsWith(u8, greeter, "for i in $(seq 240); do "));
    try testing.expect(std.mem.endsWith(u8, greeter, "sleep 1; done; exit 1"));
    // 04-desktop sec. 4: the session is left idle before the doctor measures it.
    try testing.expect(std.mem.indexOf(u8, session, "sleep 60") != null);
}

test "command: the lock shows the Super+L binding and waits for the greeter by field" {
    const locked = command(.locked)[0];
    const query = "xfconf-query -c xfce4-keyboard-shortcuts";
    try testing.expect(std.mem.indexOf(u8, locked, query) != null);
    try testing.expect(std.mem.indexOf(u8, locked, "super-l: ") != null);
    // The key itself is pressed by the cell (sendkey); the wait runs no locker.
    try testing.expect(std.mem.indexOf(u8, locked, "xflock4") == null);
    // loginctl widens its columns to the longest user name, so the rows are matched by
    // field, never by spacing (E, D03.1).
    try testing.expect(std.mem.indexOf(u8, locked, "' tester seat0 '") == null);
    try testing.expect(std.mem.indexOf(u8, locked, "$3 == \"tester\"") != null);
    try testing.expect(std.mem.indexOf(u8, locked, "$6 == \"greeter\"") != null);
    try testing.expect(std.mem.indexOf(u8, locked, "sleep 5; echo 'screen: locked'") != null);
    try testing.expect(std.mem.indexOf(u8, locked, "sudo") == null);
}

test "command: the screens of 04 sec. 2 open one application at a time, then the light variant" {
    const opens = [_]struct { expect.Check, []const u8, []const u8, []const u8 }{
        .{ .terminal, "xfce4-terminal", "pgrep -u tester -ix xfce4-terminal", "terminal: open" },
        .{ .files, "thunar", "pgrep -u tester -ix thunar", "files: open" },
        .{
            .settings,                             "xfce4-settings-manager",
            "pgrep -u tester -ix xfce4-settings-", "settings: open",
        },
    };
    inline for (opens) |o| {
        const c = command(o[0])[0];
        try testing.expect(std.mem.indexOf(u8, c, "setsid " ++ o[1]) != null);
        try testing.expect(std.mem.indexOf(u8, c, o[2]) != null);
        try testing.expect(std.mem.indexOf(u8, c, o[3]) != null);
        // The one before is closed, so the screenshot shows this one; by process name, since a
        // pattern on the command line also matches the shell that runs this command (E, D03.2).
        try testing.expect(std.mem.indexOf(u8, c, "pkill -u tester -ix xfce4-terminal;") != null);
        try testing.expect(std.mem.indexOf(u8, c, " -f ") == null);
        try testing.expect(std.mem.indexOf(u8, c, "sudo") == null);
        try testing.expect(std.mem.endsWith(u8, c, "exit 1"));
    }
    // The dark default is shown before the first application opens.
    const t = command(.terminal)[0];
    const dark = "echo \"theme: $(xfconf-query -c xsettings -p /Net/ThemeName)\"";
    try testing.expect(std.mem.indexOf(u8, t, dark) != null);
    // LK-05: the light variant by the one setting, the open window restyled in place.
    const l = command(.light)[0];
    const set = "xfconf-query -c xsettings -p /Net/ThemeName -s Zethro-Light";
    try testing.expect(std.mem.indexOf(u8, l, set) != null);
    try testing.expect(std.mem.indexOf(u8, l, dark) != null);
    try testing.expect(std.mem.indexOf(u8, l, "pkill") == null);
}
