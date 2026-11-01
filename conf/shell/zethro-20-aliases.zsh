# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 05-shell-tools sec. 1 Aliases; SH-02: one line each, none shadows a standard command.
# SH-02: long listing.
alias ll='ls -l'
# SH-02: all files but . and ..
alias la='ls -A'
# SH-02: up one directory.
alias ..='cd ..'
# SH-02: up two directories.
alias ...='cd ../..'
# SH-02: git.
alias g='git'
# SH-02: bat, which Debian installs as batcat (V); cat stays cat.
alias b='batcat'
# SH-02: fd, which Debian installs as fdfind (V).
alias fd='fdfind'
