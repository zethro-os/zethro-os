// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Step 7 `desktop` of 03-installer sec. 3, layout part (04-desktop sec. 1 and 1.1,
//! R-DESK-01; ST-11): the Xfce defaults under `/etc/xdg/zethro/xfce4/`, the session fragment
//! that puts that directory first in `XDG_CONFIG_DIRS`, the one that sets the wallpaper of a new
//! user (TH-03), and the LightDM drop-in. Debian's
//! own files stay as shipped (STANDARD CF-04). The server edition has no desktop: there the
//! step is always in place and changes nothing. The look itself is the package `zethro-theme`.
//!
//! Invariants: every file reaches its place by the validated rename of ST-02; the session
//! fragment is checked by `sh -n`, the XML files and the LightDM drop-in, which have no
//! checker on the system, by the unit tests below (CF-02).

const std = @import("std");
const step = @import("../step.zig");
/// ST-15: the boot part of the step.
pub const boot = @import("boot.zig");
/// LY-11: the menu button's icon.
pub const icons = @import("icons.zig");

pub const step_def: step.Step = .{ .name = "desktop", .check = check, .apply = apply };

const xfconf = "etc/xdg/zethro/xfce4/xfconf/xfce-perchannel-xml/";

pub const panel = xml("etc/xdg/zethro/xfce4/panel/default.xml", @embedFile("conf_xfce_panel"));
pub const xfwm4 = xml(xfconf ++ "xfwm4.xml", @embedFile("conf_xfce_xfwm4"));
pub const shortcuts = xml(
    xfconf ++ "xfce4-keyboard-shortcuts.xml",
    @embedFile("conf_xfce_shortcuts"),
);
pub const desktop = xml(xfconf ++ "xfce4-desktop.xml", @embedFile("conf_xfce_desktop"));
/// HD-20: the lid, the lock on sleep and the blanking; the rule is the security chapter's.
pub const power: step.Managed = .{
    .path = xfconf ++ "xfce4-power-manager.xml",
    .rule = "HD-20",
    .body = step.body(@embedFile("conf_xfce_power")),
    .comment = .xml,
};
/// HD-20: logind suspends on lid close.
pub const logind: step.Managed = .{
    .path = "etc/systemd/logind.conf.d/zethro.conf",
    .rule = "HD-20",
    .body = step.body(@embedFile("conf_logind")),
};
/// HD-20: light-locker locks on every suspend, ahead of Debian's entry in XDG_CONFIG_DIRS.
pub const locker: step.Managed = .{
    .path = "etc/xdg/zethro/autostart/light-locker.desktop",
    .rule = "HD-20",
    .body = step.body(@embedFile("conf_xfce_locker")),
};
/// LY-02: sourced by Debian's `/etc/X11/Xsession`.
pub const xsession: step.Managed = .{
    .path = "etc/X11/Xsession.d/56zethro-xdg",
    .rule = "LY-02",
    .body = step.body(@embedFile("conf_xfce_xsession")),
    .validate = shN,
};
/// TH-03: sourced after `56zethro-xdg`.
pub const wallpaper: step.Managed = .{
    .path = "etc/X11/Xsession.d/57zethro-wallpaper",
    .rule = "TH-03",
    .body = step.body(@embedFile("conf_xsession_wallpaper")),
    .validate = shN,
};
/// LY-04.
pub const lightdm: step.Managed = .{
    .path = "etc/lightdm/lightdm.conf.d/50-zethro.conf",
    .rule = "LY-04",
    .body = step.body(@embedFile("conf_lightdm")),
};

/// LY-07: Debian's autostart entry of Blueman's applet hidden, ahead of it in XDG_CONFIG_DIRS.
pub const blueman: step.Managed = .{
    .path = "etc/xdg/zethro/autostart/blueman.desktop",
    .rule = "LY-07",
    .body = step.body(@embedFile("conf_xfce_blueman")),
};

/// LY-11: the menu button's mark; a rc file of the panel's plugin, found through XDG_CONFIG_DIRS.
pub const whisker: step.Managed = .{
    .path = "etc/xdg/zethro/xfce4/panel/whiskermenu-7.rc",
    .rule = "LY-11",
    .body = step.body(@embedFile("conf_xfce_whisker")),
};

/// LY-09: the layout also in `/etc/skel`, so a home made at any moment starts with it.
const skel = "etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml/";
fn seed(comptime name: []const u8, comptime file: []const u8) step.Managed {
    return .{ .path = skel ++ name, .rule = "LY-09", .body = step.body(file), .comment = .xml };
}
const skel_panel = seed("xfce4-panel.xml", @embedFile("conf_xfce_panel"));
const skel_xfwm4 = seed("xfwm4.xml", @embedFile("conf_xfce_xfwm4"));
const skel_shortcuts = seed("xfce4-keyboard-shortcuts.xml", @embedFile("conf_xfce_shortcuts"));
const skel_desktop = seed("xfce4-desktop.xml", @embedFile("conf_xfce_desktop"));
const skel_power = seed("xfce4-power-manager.xml", @embedFile("conf_xfce_power"));

pub const files = [_]step.Managed{
    panel,      xfwm4,      shortcuts,      desktop,      xsession, wallpaper, lightdm,    blueman,
    skel_panel, skel_xfwm4, skel_shortcuts, skel_desktop, whisker,  power,     skel_power, logind,
    locker,
} ++ icons.files;

fn xml(comptime path: []const u8, comptime file: []const u8) step.Managed {
    return .{ .path = path, .rule = "LY-01", .body = step.body(file), .comment = .xml };
}

fn shN(c: *step.Ctx, candidate: []const u8) anyerror![]const []const u8 {
    return c.arena.dupe([]const u8, &.{ "sh", "-n", candidate });
}

pub fn check(c: *step.Ctx) !bool {
    if (c.edition == .server) return true;
    for (files) |m| if (!try step.current(c, m)) return false;
    return boot.check(c);
}

pub fn apply(c: *step.Ctx) !void {
    if (c.edition == .server) return;
    var icons_changed = false;
    for (files) |m| if (!try step.current(c, m)) {
        try step.install(c, m);
        icons_changed = icons_changed or icons.isIcon(m);
    };
    // LY-11: a cache older than the new files would hide them; a failure leaves GTK to look
    // in the directories, which it does when the cache is stale.
    if (icons_changed)
        _ = try c.run(&.{ "gtk-update-icon-cache", "-q", "-f", "-t", "/usr/share/icons/hicolor" });
    try boot.apply(c);
}

test {
    _ = boot;
    _ = icons;
    _ = @import("desktop_power_test.zig");
}

const testing = std.testing;
const fake = @import("../fake.zig");

fn has(text: []const u8, part: []const u8) bool {
    return std.mem.indexOf(u8, text, part) != null;
}

/// CF-02: well-formed enough for xfconf's parser: comments closed, every element closed in
/// order, attribute values quoted, nothing outside the one root element but comments.
fn wellFormed(text: []const u8) !void {
    var stack: [16][]const u8 = undefined;
    var depth: usize = 0;
    var roots: usize = 0;
    var i: usize = 0;
    while (std.mem.indexOfScalarPos(u8, text, i, '<')) |open| {
        if (depth == 0 and std.mem.trim(u8, text[i..open], " \n").len != 0) return error.Text;
        if (std.mem.startsWith(u8, text[open..], "<!--")) {
            const close = std.mem.indexOfPos(u8, text, open, "-->") orelse return error.Comment;
            i = close + 3;
            continue;
        }
        const close = std.mem.indexOfScalarPos(u8, text, open, '>') orelse return error.Tag;
        const tag = text[open + 1 .. close];
        if (std.mem.count(u8, tag, "\"") % 2 != 0) return error.Quote;
        const name_end = std.mem.indexOfAny(u8, tag, " /") orelse tag.len;
        if (tag.len > 0 and tag[0] == '/') {
            if (depth == 0 or !std.mem.eql(u8, stack[depth - 1], tag[1..])) return error.Order;
            depth -= 1;
        } else if (!std.mem.endsWith(u8, tag, "/")) {
            if (depth == 0) roots += 1;
            stack[depth] = tag[0..name_end];
            depth += 1;
        } else if (depth == 0) roots += 1;
        i = close + 1;
    }
    if (depth != 0 or roots != 1) return error.Unbalanced;
    if (std.mem.trim(u8, text[i..], " \n").len != 0) return error.Text;
}

test "wellFormed refuses an unclosed element, a wrong order, an open comment" {
    try wellFormed("<a><b/></a>\n");
    try testing.expectError(error.Unbalanced, wellFormed("<a><b>\n"));
    try testing.expectError(error.Order, wellFormed("<a><b></a></b>\n"));
    try testing.expectError(error.Comment, wellFormed("<!-- x <a/>\n"));
    try testing.expectError(error.Unbalanced, wellFormed("<a/><b/>\n"));
}

test "every XML file is well formed, with and without its header" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    for ([_]step.Managed{ panel, xfwm4, shortcuts, desktop }) |m| {
        try wellFormed(m.body);
        const full = try step.text(a.allocator(), m);
        try testing.expect(std.mem.startsWith(u8, full, "<!-- Managed by zethro-setup; rule "));
        try wellFormed(full);
        // GMarkup takes no XML declaration after a comment; the files have none.
        try testing.expect(!has(full, "<?xml"));
    }
}

test "panel: a top bar of 28 px and a bottom panel of 40 px, plugins as 04 sec. 1" {
    const p = panel.body;
    try testing.expect(has(p, "<channel name=\"xfce4-panel\""));
    const top = std.mem.indexOf(u8, p, "<property name=\"panel-1\"").?;
    const bottom = std.mem.indexOf(u8, p, "<property name=\"panel-2\"").?;
    try testing.expect(has(p[top..bottom], "value=\"p=6;x=0;y=0\""));
    try testing.expect(has(p[top..bottom], "<property name=\"size\" type=\"uint\" value=\"28\"/>"));
    try testing.expect(has(p[bottom..], "value=\"p=10;x=0;y=0\""));
    try testing.expect(has(p[bottom..], "<property name=\"size\" type=\"uint\" value=\"40\"/>"));
    // In order: top bar left to right, then the bottom panel.
    const order = [_][]const u8{
        "value=\"pager\"",       "value=\"separator\"",      "value=\"Make the day count!\"",
        "value=\"separator\"",   "value=\"pulseaudio\"",     "value=\"power-manager-plugin\"",
        "value=\"whiskermenu\"", "value=\"tasklist\"",       "value=\"separator\"",
        "value=\"systray\"",     "value=\"%a %d %b %H:%M\"",
    };
    var at: usize = std.mem.indexOf(u8, p, "<property name=\"plugins\"").?;
    for (order) |want| {
        at = (std.mem.indexOfPos(u8, p, at, want) orelse {
            std.debug.print("missing or out of order: {s}\n", .{want});
            return error.Order;
        }) + want.len;
    }
    // Window buttons: icons only, grouped.
    try testing.expect(has(p, "<property name=\"show-labels\" type=\"bool\" value=\"false\"/>"));
    try testing.expect(has(p, "<property name=\"grouping\" type=\"uint\" value=\"1\"/>"));
}

test "panel: no generic monitor, no managed file for one (07 sec. 3, D10.12 item 10)" {
    try testing.expect(!has(panel.body, "genmon"));
    try testing.expect(!has(panel.body, "<value type=\"int\" value=\"12\"/>"));
    for (files) |m| try testing.expect(!has(m.path, "genmon"));
}

test "LY-07: Blueman's applet hidden from the autostart, ahead of Debian's entry" {
    try testing.expectEqualStrings("etc/xdg/zethro/autostart/blueman.desktop", blueman.path);
    try testing.expectEqualStrings("LY-07", blueman.rule);
    try testing.expect(has(blueman.body, "[Desktop Entry]\n"));
    try testing.expect(has(blueman.body, "\nHidden=true\n"));
    var found = false;
    for (files) |m| found = found or std.mem.eql(u8, m.path, blueman.path);
    try testing.expect(found);
}

test "LY-09: /etc/skel seeded with the layout, the panel as its channel file" {
    const want = [_]struct { []const u8, []const u8 }{
        .{ skel ++ "xfce4-panel.xml", panel.body },
        .{ skel ++ "xfwm4.xml", xfwm4.body },
        .{ skel ++ "xfce4-keyboard-shortcuts.xml", shortcuts.body },
        .{ skel ++ "xfce4-desktop.xml", desktop.body },
    };
    for (want) |w| {
        var found = false;
        for (files) |m| {
            if (!std.mem.eql(u8, m.path, w[0])) continue;
            found = true;
            try testing.expectEqualStrings("LY-09", m.rule);
            try testing.expectEqualStrings(w[1], m.body);
        }
        try testing.expect(found);
    }
}

test "LY-11: the menu button shows the icon zethro-menu by name, no title" {
    try testing.expectEqualStrings("etc/xdg/zethro/xfce4/panel/whiskermenu-7.rc", whisker.path);
    try testing.expectEqualStrings("LY-11", whisker.rule);
    try testing.expect(has(whisker.body, "button-icon=zethro-menu\n"));
    try testing.expect(!has(whisker.body, "/usr/share/zethro/theme/mark"));
    try testing.expect(has(whisker.body, "button-icon-visible=true\n"));
    try testing.expect(has(whisker.body, "button-title-visible=false\n"));
    try testing.expect(has(whisker.body, "[General]\n"));
    var found = false;
    for (files) |m| found = found or std.mem.eql(u8, m.path, whisker.path);
    try testing.expect(found);
}

test "xfwm4: two workspaces, buttons at the right, previews, compositing and vsync" {
    for ([_][]const u8{
        "<property name=\"workspace_count\" type=\"int\" value=\"2\"/>",
        "<property name=\"button_layout\" type=\"string\" value=\"O|HMC\"/>",
        "<property name=\"cycle_preview\" type=\"bool\" value=\"true\"/>",
        "<property name=\"use_compositing\" type=\"bool\" value=\"true\"/>",
        "<property name=\"vblank_mode\" type=\"string\" value=\"auto\"/>",
    }) |want| try testing.expect(has(xfwm4.body, want));
}

test "shortcuts: Super the menu, Super+T a terminal, Super+L the lock" {
    const s = shortcuts.body;
    try testing.expect(has(s, "<property name=\"custom\" type=\"empty\">"));
    const menu = "name=\"Super_L\" type=\"string\" value=\"xfce4-popup-whiskermenu\"";
    try testing.expect(has(s, menu));
    try testing.expect(has(s, "name=\"&lt;Super&gt;t\" type=\"string\" value=\"exo-open " ++
        "--launch TerminalEmulator\""));
    try testing.expect(has(s, "name=\"&lt;Super&gt;l\" type=\"string\" value=\"xflock4\""));
    try testing.expect(has(desktop.body, "<property name=\"style\" type=\"int\" value=\"0\"/>"));
}

test "lightdm: the user list shown and the Xfce session, in the seat section" {
    var section: []const u8 = "";
    var seen: usize = 0;
    var lines = std.mem.splitScalar(u8, lightdm.body, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        if (line[0] == '[') {
            section = line;
            continue;
        }
        try testing.expectEqualStrings("[Seat:*]", section);
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse return error.NoAssignment;
        const key, const value = .{ line[0..eq], line[eq + 1 ..] };
        if (std.mem.eql(u8, key, "greeter-hide-users")) {
            try testing.expectEqualStrings("false", value);
        } else if (std.mem.eql(u8, key, "user-session")) {
            try testing.expectEqualStrings("xfce", value);
        } else if (std.mem.eql(u8, key, "session-setup-script")) {
            // LY-10: the greeter's own session ended once the user's is up.
            try testing.expectEqualStrings("/usr/lib/zethro/greeter-end", value);
        } else return error.UnknownKey;
        seen += 1;
    }
    try testing.expectEqual(@as(usize, 3), seen);
}

test "the session fragment puts /etc/xdg/zethro first, once, and tells D-Bus" {
    const x = xsession.body;
    // TH-01: the theme's defaults after the layout, before Debian's.
    const dirs = "XDG_CONFIG_DIRS=/etc/xdg/zethro:/usr/share/zethro/theme/xdg:${XDG_CONFIG_DIRS:-";
    try testing.expect(has(x, dirs));
    try testing.expect(has(x, "*:/etc/xdg/zethro:*) ;;"));
    try testing.expect(has(x, "dbus-update-activation-environment --systemd XDG_CONFIG_DIRS"));
    // run-parts takes no name with a dot (V, Debian's Xsession).
    try testing.expect(std.mem.indexOfScalar(u8, std.fs.path.basename(xsession.path), '.') == null);
}

test "the wallpaper fragment: set 1 at the output's size, only without user settings" {
    const p = wallpaper.body;
    try testing.expectEqualStrings("etc/X11/Xsession.d/57zethro-wallpaper", wallpaper.path);
    try testing.expect(has(p, "if [ ! -e \"$HOME/.config/xfce4/xfconf/xfce-perchannel-xml/" ++
        "xfce4-desktop.xml\" ]"));
    try testing.expect(has(p, "/backdrop/screen0/monitor$out/workspace0"));
    try testing.expect(has(p, "/usr/share/backgrounds/zethro/1/zethro-1-$size.png"));
    try testing.expect(has(p, "for s in 1366x768 1920x1080 2560x1440; do"));
    try testing.expect(has(p, "size=3840x2160"));
    const base = std.fs.path.basename(wallpaper.path);
    try testing.expect(std.mem.indexOfScalar(u8, base, '.') == null);
    // After 56zethro-xdg, which hands XDG_CONFIG_DIRS to D-Bus first.
    try testing.expect(std.mem.order(u8, xsession.path, wallpaper.path) == .lt);
}

test "server: in place, nothing written" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .server;
    try testing.expect(try check(&t.ctx));
    try apply(&t.ctx);
    try testing.expect(try t.ctx.read(panel.path) == null);
    try testing.expectEqual(@as(usize, 0), t.fake.calls.items.len);
}

test "desktop: every file written, the fragment checked by sh -n, Debian's files untouched" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    const debian_panel = "etc/xdg/xfce4/panel/default.xml";
    try t.write(debian_panel, "<channel name=\"xfce4-panel\"/>\n");
    inline for (boot.theme_files) |f| try t.write(boot.theme_source ++ "/" ++ f, f);
    try t.fake.answer(
        "update-alternatives --query default.plymouth",
        "Value: " ++ boot.plymouth_theme ++ "\n",
    );
    try testing.expect(!try check(&t.ctx));
    try apply(&t.ctx);
    for (files) |m| try testing.expect(try step.current(&t.ctx, m));
    try testing.expect(t.fake.called("sh -n "));
    try testing.expectEqualStrings(
        "<channel name=\"xfce4-panel\"/>\n",
        (try t.ctx.read(debian_panel)).?,
    );
    try testing.expect(try check(&t.ctx));
}

test "desktop: a fragment sh refuses leaves the old one" {
    var t = try fake.Root.init();
    defer t.deinit();
    t.ctx.edition = .desktop;
    try t.write(xsession.path, "old\n");
    try t.fake.refuse("sh -n", "syntax error");
    try testing.expectError(error.Invalid, apply(&t.ctx));
    try testing.expectEqualStrings("old\n", (try t.ctx.read(xsession.path)).?);
}

test "LY-11: the panel's default names the menu button's icon, the rc file alone is not read" {
    const p = panel.body;
    const at = std.mem.indexOf(u8, p, "<property name=\"plugin-7\"").?;
    const end = std.mem.indexOfPos(u8, p, at, "<property name=\"plugin-8\"").?;
    const icon = "<property name=\"button-icon\" type=\"string\" value=\"zethro-menu\"/>";
    const title = "<property name=\"show-button-title\" type=\"bool\" value=\"false\"/>";
    try testing.expect(has(p[at..end], icon));
    try testing.expect(has(p[at..end], title));
}
