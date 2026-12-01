# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 05-shell-tools sec. 1 Prompt: Starship with the Zethro configuration (L-04).
export STARSHIP_CONFIG=/etc/zethro/starship.toml
if (( $+commands[starship] )); then
    eval "$(starship init zsh)"
fi
