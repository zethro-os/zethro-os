# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 05-shell-tools SH-01: loads the Zethro configuration in order. A user's ~/.zshrc sources
# this file, so only interactive shells read it (SH-03).
for zethro_part in /etc/zsh/zshrc.d/zethro-*.zsh(N); do
    source "$zethro_part"
done
unset zethro_part
