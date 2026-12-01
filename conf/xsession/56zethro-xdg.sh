# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 04-desktop LY-02 (STANDARD LG-02 exception): sourced by Debian's /etc/X11/Xsession; puts
# /etc/xdg/zethro, then the theme's defaults (TH-01), before the other configuration
# directories, for the session and for the D-Bus services it starts (xfconfd), as Debian's
# 55xfce4-session does for XDG_DATA_DIRS.
# Fixed strings only.
# Installed without the .sh suffix: run-parts takes no name with a dot.
# shellcheck shell=sh
case ":${XDG_CONFIG_DIRS:-/etc/xdg}:" in
*:/etc/xdg/zethro:*) ;;
*) XDG_CONFIG_DIRS=/etc/xdg/zethro:/usr/share/zethro/theme/xdg:${XDG_CONFIG_DIRS:-/etc/xdg} ;;
esac
export XDG_CONFIG_DIRS
if [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] &&
	command -v dbus-update-activation-environment >/dev/null; then
	dbus-update-activation-environment --systemd XDG_CONFIG_DIRS
fi
