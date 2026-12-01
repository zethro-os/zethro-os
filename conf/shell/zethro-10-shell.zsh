# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 05-shell-tools sec. 1 History: 100,000 lines, shared between terminals, with timestamps,
# duplicates dropped.
HISTFILE=~/.zsh_history
HISTSIZE=100000
SAVEHIST=100000
setopt SHARE_HISTORY EXTENDED_HISTORY HIST_IGNORE_ALL_DUPS
# 05 ED-04: the login environment of /etc/profile.d/zethro.sh, which Debian's zsh never reads.
emulate sh -c '. /etc/profile.d/zethro.sh'
# 05 sec. 1 Completion: zsh's own, menu style, case insensitive, with descriptions.
autoload -Uz compinit && compinit
zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
zstyle ':completion:*:descriptions' format '%B%d%b'
# 05 sec. 1 Keys: Emacs bindings; Ctrl+Left and Ctrl+Right by word; Home and End.
bindkey -e
bindkey '^[[1;5D' backward-word
bindkey '^[[1;5C' forward-word
bindkey '^[[H' beginning-of-line
bindkey '^[[F' end-of-line
# 05 sec. 1 History: Ctrl+R through fzf (V: path of Debian 13's fzf).
source /usr/share/doc/fzf/examples/key-bindings.zsh
# 05 sec. 1 Suggestions: from history, accepted with the right arrow, the plugin's default.
source /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh
# 05 sec. 1 Colours: ls from dircolors until the theme's scheme (D03.2); less keeps colours.
eval "$(dircolors -b)"
export LESS='-R'
