// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! The Plymouth theme of 04-desktop sec. 2.1 and BT-03, written from the design sheet: the
//! theme file and the script of Plymouth's `script` plugin. Its images are rendered by
//! `theme.zig` from `theme_boot.zig`.
//!
//! Invariants: the same sheet gives the same bytes (TH-01); a colour enters the script only
//! after `gen.hex` accepted it (SC-04).

const std = @import("std");
const Io = std.Io;
const gen = @import("theme_gen.zig");
const boot = @import("theme_boot.zig");

const Variant = gen.Variant;
const Error = boot.Error;
const header = boot.header;
const paths = boot.paths;

/// The five arcs, each fading in after the one outside it, once (sec. 2.1).
const arcs =
    \\cx = Window.GetX() + Window.GetWidth() / 2;
    \\cy = Window.GetY() + Window.GetHeight() / 2;
    \\for (i = 0; i < 5; i++) {
    \\  arc[i].image = Image("arc" + (i + 1) + ".png");
    \\  arc[i].sprite = Sprite(arc[i].image);
    \\  arc[i].sprite.SetX(cx - arc[i].image.GetWidth() / 2);
    \\  arc[i].sprite.SetY(cy - arc[i].image.GetHeight() / 2);
    \\  arc[i].sprite.SetOpacity(0);
    \\}
    \\frame = 0;
    \\fun refresh_callback() {
    \\  if (frame < 80) {
    \\    frame++;
    \\    for (i = 0; i < 5; i++) {
    \\      o = (frame - i * 12) / 12;
    \\      if (o < 0) o = 0;
    \\      if (o > 1) o = 1;
    \\      arc[i].sprite.SetOpacity(o);
    \\    }
    \\  }
    \\}
    \\Plymouth.SetRefreshFunction(refresh_callback);
    \\
;

/// Messages and the passphrase prompt in muted under the mark; the passphrase as dots.
const text_and_prompt =
    \\message_sprite = Sprite();
    \\fun message_callback(text) {
    \\  message_image = text_image(text);
    \\  message_sprite.SetImage(message_image);
    \\  message_sprite.SetX(cx - message_image.GetWidth() / 2);
    \\  message_sprite.SetY(cy + 170);
    \\}
    \\Plymouth.SetMessageFunction(message_callback);
    \\dot_image = Image("dot.png");
    \\prompt_sprite = Sprite();
    \\fun display_password_callback(prompt, bullets) {
    \\  prompt_image = text_image(prompt);
    \\  prompt_sprite.SetImage(prompt_image);
    \\  prompt_sprite.SetX(cx - prompt_image.GetWidth() / 2);
    \\  prompt_sprite.SetY(cy + 140);
    \\  prompt_sprite.SetOpacity(1);
    \\  i = 0;
    \\  while (i < bullets) {
    \\    if (!dots[i]) dots[i] = Sprite(dot_image);
    \\    dots[i].SetX(cx - bullets * 10 + i * 20);
    \\    dots[i].SetY(cy + 170);
    \\    dots[i].SetOpacity(1);
    \\    i++;
    \\  }
    \\  while (dots[i]) {
    \\    dots[i].SetOpacity(0);
    \\    i++;
    \\  }
    \\}
    \\Plymouth.SetDisplayPasswordFunction(display_password_callback);
    \\fun display_normal_callback() {
    \\  prompt_sprite.SetOpacity(0);
    \\  i = 0;
    \\  while (dots[i]) {
    \\    dots[i].SetOpacity(0);
    \\    i++;
    \\  }
    \\}
    \\Plymouth.SetDisplayNormalFunction(display_normal_callback);
    \\
;

/// `zethro.plymouth` (BT-03): the `script` plugin with the theme's script.
pub fn theme(w: *Io.Writer) Error!void {
    try w.print(
        \\# {s}
        \\[Plymouth Theme]
        \\Name=Zethro
        \\Description=The Zethro mark drawn arc by arc (04-desktop sec. 2.1)
        \\ModuleName=script
        \\
        \\[script]
        \\ImageDir=/{s}
        \\ScriptFile=/{s}/zethro.script
        \\
    , .{ header, paths.plymouth, paths.plymouth });
}

/// The colour as three fractions, Plymouth's form.
fn fractions(w: *Io.Writer, colour: []const u8) Error!void {
    const c = try gen.hex(colour);
    try w.print("{d:.3}, {d:.3}, {d:.3}", .{
        @as(f32, @floatFromInt(c[0])) / 255,
        @as(f32, @floatFromInt(c[1])) / 255,
        @as(f32, @floatFromInt(c[2])) / 255,
    });
}

/// `zethro.script` (sec. 2.1): the gradient, the five arcs shown one after the other from the
/// outside in, once; messages and the passphrase prompt in muted under the mark, the
/// passphrase as dots.
pub fn script(w: *Io.Writer, v: Variant) Error!void {
    try w.print("# {s}\nWindow.SetBackgroundTopColor(", .{header});
    try fractions(w, v.bg);
    try w.writeAll(");\nWindow.SetBackgroundBottomColor(");
    try fractions(w, v.gradient_to);
    try w.writeAll(");\n");
    try w.writeAll(arcs);
    try w.writeAll("fun text_image(text) {\n  return Image.Text(text, ");
    try fractions(w, v.muted);
    try w.writeAll(");\n}\n");
    try w.writeAll(text_and_prompt);
}
