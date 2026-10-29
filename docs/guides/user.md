# User guide

The desktop and the shell of Zethro OS, for the first day (R-DOC-03). The administrator's
side, the network, the firewall and the updates, is in the [administrator guide](admin.md).

## The desktop

The top bar shows the workspace at the left, a motto in the centre and the network, sound
and battery at the right. The bottom panel holds the application menu with the Zethro mark
at the left, the open windows as icons, and the tray and the clock at the right. The desktop
itself is the wallpaper; a right click opens the application menu.

| Keys | Does |
|---|---|
| Super | Opens the application menu |
| Super+T | Opens a terminal |
| Super+E | Opens the file manager |
| Super+L | Locks the screen |
| Print | Takes a screenshot |
| Alt+Tab | Switches windows, with previews |
| Ctrl+Alt+Left, Ctrl+Alt+Right | Switches between the two workspaces |

Dark is the default. Light is one setting: Settings, Appearance, `Zethro-Light`; it applies
at once, without logging out. Wi-Fi, Bluetooth, sound, displays and printers are set in the
settings application, without the terminal.

## The shell

The terminal runs zsh with the Zethro configuration. The prompt shows the user and host, the
directory and the git branch. Commands that exist are shown green as you type, unknown ones
red; a grey suggestion from the history is taken with the right arrow; `Ctrl+R` searches the
history.

| Alias | For |
|---|---|
| `ll`, `la` | `ls -l`, `ls -A` |
| `..`, `...` | One and two directories up |
| `g` | `git` |
| `b` | `batcat`, a `cat` with colours; `cat` stays `cat` |
| `fd` | `fdfind`, the file finder |

Editors: `nano` and `micro` in the terminal, Lite XL on the desktop, which is also the
`EDITOR` of the desktop's terminals; `micro` is the server's. Midnight Commander (`mc`) is a
file manager in the terminal.

## Programming

GCC, Python 3.13, Zig 0.17.0 and git are installed. `/usr/share/zethro/examples` holds a
small program in C, Python and Zig, each with a comment on how to build it:

```
$ cp -r /usr/share/zethro/examples ~/examples && cd ~/examples
$ make
```

`pip` installs only into a virtual environment, so the system's Python stays as Debian
ships it:

```
$ python3 -m venv ~/venv && . ~/venv/bin/activate
$ pip install requests
```

## When something looks wrong

`sudo zethro-doctor` checks the whole system and prints one line per check, `ok`, `FAIL` or
`warn`, with what it found. Its last line counts them.
