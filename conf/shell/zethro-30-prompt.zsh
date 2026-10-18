# SPDX-License-Identifier: BSD-2-Clause
# 05-shell-tools sec. 1 Prompt: Starship with the Zethro configuration (L-04).
export STARSHIP_CONFIG=/etc/zethro/starship.toml
if (( $+commands[starship] )); then
    eval "$(starship init zsh)"
fi
