# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# shellcheck shell=sh
# Login environment of the desktop edition (05-shell-tools ED-04, sec. 3 Python); interactive
# zsh sources it from zethro-10-shell.zsh, as Debian's zsh reads no /etc/profile.
export EDITOR=lite-xl
export PIP_REQUIRE_VIRTUALENV=true
# ED-04, D10.12: the system's directories at the end of PATH, once.
case ":$PATH:" in *:/usr/sbin:*) ;; *) PATH="$PATH:/usr/sbin:/sbin" ;; esac
export PATH
