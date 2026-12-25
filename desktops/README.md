# Desktops

`symboot desktop` copies one session out of this tree. It does not layer
packages and it does not reboot. On Omarchy (`ID=omarchy`) the Sway,
Hyprland, and GNOME copies are refused, because they would replace
Omarchy's Hyprland config and Foot theme. A new Sway Atomic machine uses
`symboot install --desktop sway`, which builds the systools toolbox and
then copies this Sway session. `--ostree` is a separate run.

```bash
symboot update
symboot update sway
symboot desktop sway
symboot desktop hyprland
symboot desktop gnome
symboot desktop sway --dry-run
```

`symboot update` is the command after a git pull. On Sway Atomic it
copies the Sway session. It also refreshes Hyprland when
`~/.config/hypr/hyprland.lua` is already installed. It does not build
the toolbox, layer packages, or reboot. A running Sway session takes
the new key bindings without a Sway reload. Foot keeps an existing
`font=` line, and an existing Foot size is kept when no text size has
been saved yet.

| Name | What it installs |
|------|------------------|
| `sway` | Sway drop-ins, screen layout, volume and brightness bars, agent list, the shared bar, Rofi theme, dunst, swaylock, Foot themes |
| `hyprland` | Hyprland config, its helpers, the shared bar, Foot themes |
| `gnome` | Ptyxis palettes, Foot themes, and the palette keybindings |

`gnome` is the terminal palette set. It is not a GNOME Shell session.
Foot keeps an existing `font=` line. A new `foot.ini` includes `theme-unicorn`.
On Sway, Ctrl+Alt+Shift+T cycles that theme and Ctrl+Alt+Shift+P goes back.
The next Foot window picks it up. Super+Space opens the dot menu, and so
does a click on the four dots. Super+D opens it too. Super+Ctrl+G opens
the Do list on its own. Super+Ctrl+D opens the app list. The first page
is Apps, Term, Emacs, Web, and Files, then Do, Look, Desk, Capture, and
Session. Do keeps your lines in
`~/.config/desktop/todos`. New adds one. Choosing a line marks it done,
and Done puts it back. Issues shows a cached GitHub list. Refresh fills
that cache. `~/.config/desktop/issues.watch`, one `org/repo` per line,
chooses the repositories. With no watch file, Issues is the open issues
assigned to you.
Return runs a row. Right or Super+L opens a row that leads somewhere.
Left, Super+H, or Escape goes back one level. On the first page, Escape
closes the menu. App launches match Omarchy: Super+Return starts Foot,
Super+Ctrl+B and Super+Shift+B open Firefox, Super+Ctrl+F and Super+Shift+F open files, and Super+Ctrl+N and Super+Shift+N
open Emacs. The current track sits to the right of the clock, and Look
can hide that title. The block robot opens the agent list. When `symserve`
is on PATH, that list adds a SymServe section for windows running it.
Look sets Space on each monitor, from More space through Normal space
to Less space in quarter steps, and the text size (10 pt, then 9, 11,
12, 14, or 16). Capture starts a recording.
Session holds a reminder or stay awake. The bar leaves a mark while a
microphone, camera, or screen share is live. Notifications use dunst, and
the menu uses the purple Rofi theme. On battery, a notice fires once
on the way down at 20%, 10%, 5%, and 2%. Charging past a level lets
that notice fire again.

## Sway keys

Super+arrows and Super+H/J/K/L move focus. Fedora's layout keys stay.
App launches match Omarchy. Super+Shift+L still moves a window right.

| Chord | Action |
| --- | --- |
| Super+Return | Foot |
| Super+Shift+Return | Firefox |
| Super+Shift+B | Firefox |
| Super+Ctrl+B | Firefox |
| Super+Shift+F | Files |
| Super+Ctrl+F | Files |
| Super+Shift+N | Emacs, or focus the Emacs window |
| Super+Ctrl+N | Emacs, or focus the Emacs window |
| Super+Space | Dot menu. Press again to close it |
| Super+D | Dot menu. Press again to close it |
| Super+Ctrl+D | App list. Press again to close it |
| Super+Ctrl+G | Do list. Press again to close it |
| Super+Alt+Space | App list. Press again to close it |
| Super+Shift+Alt+M | Spotify, or focus its window |
| Super+Ctrl+M | Spotify, or focus its window |
| Super+Ctrl+A | Agent list |
| Super+Ctrl+U | This machine's usage under the bar. Press again for online hosts in `~/.config/desktop/usage.hosts`. Press again to close |
| Super+Ctrl+C | Stay awake. Press again to allow idle |
| Super+Q | Close the window |
| Super+Shift+Q | Close the window |
| Super+M | Hide the window on the scratchpad |
| Super+Minus | Show the scratchpad |
| Super+Shift+Minus | Send the window to the scratchpad |
| Super+T | Float the window |
| Super+Shift+Space | Float the window |
| Super+Y | Focus the tiles or the floating windows |
| Super+arrows | Move focus |
| Super+H / J / K / L | Move focus |
| Super+Shift+arrows | Move the window |
| Super+Shift+H / J / K / L | Move the window |
| Super+B | Split horizontal |
| Super+V | Split vertical |
| Super+E | Toggle the split |
| Super+W | Tabbed layout |
| Super+S | Stacking layout |
| Super+F | Fullscreen |
| Super+A | Focus the parent container |
| Super+R | Resize mode. Escape leaves it |
| Super+1 … 0 | Go to workspace 1–10 |
| Super+Shift+1 … 0 | Move the window to that workspace |
| Super+N | New workspace on the last screen |
| Super+Tab | Next workspace |
| Super+Shift+Tab | Previous workspace |
| Super+Ctrl+Tab | Last workspace |
| Super+Page Up / Page Down | Previous or next workspace |
| Super+Shift+Page Up / Page Down | Take the window to that workspace |
| Super+Ctrl+L | Lock |
| Super+Escape | Exit Sway |
| Super+Shift+E | Exit Sway |
| Super+Shift+S | Screenshot a region |
| Super+Ctrl+S | Screenshot a region |
| Super+Shift+C | Reload Sway |
| Super+Pause | Pass the next keys through to the window |
| Super+Ctrl+T | Next Foot theme |
| Ctrl+Alt+Shift+T | Next Foot theme |
| Ctrl+Alt+Shift+P | Previous Foot theme |
| Super+Ctrl+W | Next background |
| Super+Ctrl+Space | Next background |
| Ctrl+Alt+Shift+B | Next background |
| Volume keys | Louder, quieter, or mute |
| Brightness keys | Brighter or dimmer |
| Media keys | Play, pause, next, or previous |

## Hyprland keys

A Super tap opens the window list. Super+Space opens the same dot menu.
Super+arrows move focus, the same as Sway and Omarchy.

| Chord | Action |
| --- | --- |
| Super | Window list. Tap again to close it |
| Super+Return | Foot |
| Super+Shift+Return | Firefox |
| Super+Shift+B | Firefox |
| Super+Ctrl+B | Firefox |
| Super+Shift+F | Files |
| Super+Ctrl+F | Files |
| Super+Shift+N | Emacs, or focus the Emacs window |
| Super+Ctrl+N | Emacs, or focus the Emacs window |
| Super+Space | Dot menu. Press again to close it |
| Super+D | Dot menu. Press again to close it |
| Super+Ctrl+D | App list |
| Super+Ctrl+G | Do list. Press again to close it |
| Super+Alt+Space | App list |
| Super+Shift+Alt+M | Spotify, or focus its window |
| Super+Ctrl+M | Spotify, or focus its window |
| Super+Ctrl+U | This machine's usage under the bar. Press again for online hosts in `~/.config/desktop/usage.hosts`. Press again to close |
| Super+Ctrl+C | Stay awake. Press again to allow idle |
| Super+Q | Close the window |
| Super+F | Fullscreen |
| Super+Alt+F | Full width |
| Super+T | Float the window |
| Super+M | Hide the window on the scratchpad |
| Super+S | Show or hide the scratchpad |
| Super+arrows | Move focus |
| Super+Shift+arrows | Move the window |
| Super+minus / Super+equal | Narrow or widen |
| Super+Shift+minus / Super+Shift+equal | Shorter or taller |
| Super+K | This key list |
| Super+1 … 9 | Go to that workspace |
| Super+0 | Go to workspace 10 |
| Super+Shift+number | Move the window to that workspace |
| Super+Tab | Next workspace on this screen |
| Super+Shift+Tab | Previous workspace on this screen |
| Super+Ctrl+Tab | Last workspace |
| Super+Page Up / Page Down | Previous or next workspace, wrapping 1–10 |
| Super+Shift+Page Up / Page Down | Take the window along |
| Super+Ctrl+L | Lock |
| Super+Escape | Log out |
| Super+Shift+E | Log out |
| Print | Screenshot a region |
| Super+Shift+S | Screenshot a region |
| Super+Ctrl+S | Screenshot a region |
| Super+Ctrl+T | Next Foot theme |
| Super+Ctrl+W | Next background |
| Super+Ctrl+Space | Next background |
| Ctrl+Alt+Shift+B | Next background |
| Volume, brightness, media keys | Laptop keys, including on the lock screen |

Hyprland's desktop packages (hyprland, hyprpaper, mako, and the rest) are
not installed by this command. Window classes in this copy use `org.symworx`.

`emacs-pgtk` is layered by `symboot install --ostree` on Sway Atomic. This
repo does not copy an Emacs config, and `symboot install --root` does not
either.
