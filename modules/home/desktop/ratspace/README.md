---
type: Home Manager Module
title: Ratspace settings and key bindings (fmf.desktop.ratspace)
description: Configures the Ratspace desktop with key bindings that follow the Hyprland module, and lists the differences.
resource: ./default.nix
tags: [home, desktop, ratspace]
---

# Ratspace settings and key bindings

Writes `~/.config/ratspace/ratspace.toml`. The [NixOS module](../../../nixos/desktop/ratspace/README.md) adds
Ratspace to the login screen.

## Options

- `enable`: write the configuration (default: `false`).
- `settings`: more settings, merged with the module's. See the
  [Ratspace configuration](https://ratspace.io/docs/configuration.html).

```nix
fmf.desktop.ratspace = {
  enable = true;
  settings.output.scale = 1.5;
};
```

After a change, run `ratspace reload` in a Ratspace terminal.

## Rules

`binds.nix` follows `../hyperland/binds.nix`. When you change a key there, change it here too. Ratspace puts one
leader modifier (here **ALT**) in front of every shortcut, so:

- An ALT shortcut is the same as in Hyprland.
- A SUPER shortcut needs ALT too: SUPER + L becomes SUPER + ALT + L.
- `Print` and the media keys cannot be bound. ALT + F-key replaces them.
- Ratspace's own features are on SUPER + ALT + their default Ratspace key.

Tabs are the equivalent of workspaces, and panes of windows.

## The same as in Hyprland

| Keys | Action |
| --- | --- |
| ALT + Return | Terminal (Ratspace's own, not kitty) |
| SUPER + ALT + Return | kitty with tmux |
| ALT + SHIFT + Q | Close the pane and its apps |
| ALT + B / D / E | Brave, app launcher, emoji picker |
| ALT + N / V | Notifications, clipboard history (Ratspace's own) |
| ALT + H J K L | Focus the pane in that direction |
| ALT + SHIFT + H J K L | Move the pane |
| ALT + F | Maximize: fill the screen, and the app keeps its tabs and toolbar |
| ALT + SHIFT + F | Fullscreen, like F11 in a browser |
| ALT + Tab | Next layout |
| SUPER + ALT + V | Float or tile the pane |
| CTRL + ALT + Left / Right | Previous or next tab |
| ALT + 1 to 9 | Go to the tab |
| ALT + SHIFT + 1 to 9 | Move the pane to the tab and follow it |
| SUPER + ALT + CTRL + L | Log out and stop all programs |
| ALT + drag | Move a pane |

## Changed

| Hyprland | Ratspace | Action |
| --- | --- | --- |
| SUPER + L | SUPER + ALT + L | Lock (`physlock`, on a text console) |
| SUPER + SHIFT + Return | SUPER + ALT + SHIFT + Return | Floating terminal; the same keys close it and its shell |
| SUPER + M, SUPER + SHIFT + M | SUPER + ALT + M | Next layout |
| Mute, volume down, volume up | ALT + F1, F2, F3 | Volume |
| Previous, play, next | ALT + F4, F5, F6 | Player |
| Brightness down, up | ALT + F7, F8 | Brightness |
| Print | ALT + F11 | Window Capture: a screenshot of a pane or app |
| ALT + ` , SUPER + ` (scratchpads) | ALT + ` , SUPER + ALT + ` | Floating scratchpad terminal, see below |

If the F-keys send media keys, hold Fn too.

### Scratchpads

Each scratchpad is a floating tmux session. The same keys show and hide it. Programs in it keep running while it is
hidden, and it follows you to other tabs. Log out stops it. Use scratchpads for terminal programs: a graphical app
that you start there is not kept in the scratchpad. They do not open in the Space view.

## Not available

Ratspace has no equivalent for these: tab 10, silent moves (SUPER + SHIFT + number), moves to the next or previous
tab, moving a window to a scratchpad, master-layout controls (ALT + M, Z, U), pseudo-tiling (ALT + P), multiple
monitors, the color picker, area screenshots, screen recording keys, the waybar theme switcher, and a bar that is
always on (Ratspace does not reserve space for one).

## Ratspace only

| Keys | Action |
| --- | --- |
| SUPER + ALT + T / X | New tab, close tab |
| SUPER + ALT + W | Close the app and keep its shell |
| SUPER + ALT + Z | Switch between an app and its shell |
| SUPER + ALT + C | Component picker |
| SUPER + ALT + Space | Space view (all panes on a canvas) |
| SUPER + ALT + R | Resize mode: H J K L, then Enter |
| SUPER + ALT + P | Show the pane on all tabs |
| SUPER + ALT + E | Open the scrollback in an editor |
| SUPER + ALT + A, + SHIFT | Go to a pane that needs attention, go back |
| SUPER + ALT + D | Detach: return to the greeter and keep programs running |
| SUPER + ALT + = / - / 0 | Font size |
| Hold ALT + SHIFT | Status bar: tabs, clock, battery, network, load (i3status) |
| SUPER + ALT + B | Show or hide waybar, when `fmf.desktop.addons.waybar` is enabled. It covers the top of the panes |
