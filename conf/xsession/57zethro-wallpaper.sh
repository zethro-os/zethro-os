# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 04-desktop TH-03 (STANDARD LG-02 exception): sourced by Debian's /etc/X11/Xsession after
# 56zethro-xdg. A user without desktop settings gets wallpaper set 1 on every connected
# output, at the size nearest above the output's width, the largest when none is.
# Installed without the .sh suffix: run-parts takes no name with a dot.
# shellcheck shell=sh
if [ ! -e "$HOME/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-desktop.xml" ] &&
	command -v xrandr >/dev/null && command -v xfconf-query >/dev/null; then
	xrandr --query | while read -r out state rest; do
		[ "$state" = connected ] || continue
		w=$(printf '%s\n' "$rest" | sed -n 's/^\(primary \)\{0,1\}\([0-9]*\)x.*/\2/p')
		size=3840x2160
		for s in 1366x768 1920x1080 2560x1440; do
			if [ -n "$w" ] && [ "$w" -le "${s%x*}" ]; then size=$s && break; fi
		done
		p=/backdrop/screen0/monitor$out/workspace0
		xfconf-query -c xfce4-desktop -p "$p/last-image" -n -t string \
			-s "/usr/share/backgrounds/zethro/1/zethro-1-$size.png"
		xfconf-query -c xfce4-desktop -p "$p/image-style" -n -t int -s 5
	done
fi
