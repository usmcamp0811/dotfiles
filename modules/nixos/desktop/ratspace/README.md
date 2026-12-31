---
type: NixOS Module
title: Ratspace desktop session (fmf.desktop.ratspace)
description: Adds the Ratspace Wayland desktop to the login screen next to the other desktops, with a screen lock and screen sharing.
resource: ./default.nix
tags: [desktop, ratspace, wayland]
---

# Ratspace desktop session

[Ratspace](https://ratspace.io) is a Wayland desktop with a built-in terminal multiplexer. This module adds it to
the greeter's session list. It does not change the default session, so a host can offer Hyprland and Ratspace.

The key bindings are in the [Home Manager module](../../../home/desktop/ratspace/README.md). Enable both:

```nix
# System configuration
fmf.desktop.ratspace.enable = true;

# Home Manager configuration
fmf.desktop.ratspace.enable = true;
```

At the login screen, select **Ratspace** in the session menu. SDDM remembers the last session that you used.

## How it works

- **Package**: `pkgs.ratspace` comes from the `ratspace` pin in `.tack/pins.toml` through
  `overlays/flake-inputs`. It is not in nixpkgs.
- **Session**: the greeter runs `ratspace open desktop --tty`. If you detach, the programs keep running and the next
  login returns to them. If you log out, they stop.
- **Lock**: Ratspace has no session-lock protocol, so `swaylock` cannot lock it. `physlock` locks all virtual
  terminals and asks for your password on a text console. It also locks before sleep, but only while Ratspace is on
  screen. There is no lock after idle time.
- **Screen sharing**: `xdg-desktop-portal-wlr`, only for Ratspace. Hyprland keeps its own portal.

Services that Hyprland starts (waybar, swayidle, swww) do not run in Ratspace.

## Limits

- **One display.** Ratspace uses the first connected connector of the seat's primary GPU. It has no setting to
  select a GPU or a connector. On a host with two GPUs, connect the display to the primary (boot) GPU.
- Set the display scale with `fmf.desktop.ratspace.settings.output.scale` in Home Manager.

## Troubleshooting

If the login returns to the greeter, log in to Hyprland or a text console (Ctrl + Alt + F3) and read the session log:

```sh
tail -n 50 ~/.local/share/sddm/wayland-session.log
```

- `no connected DRM output`: the display is not on the primary GPU. This command prints `1` for the boot GPU, and
  the connectors that each GPU has:

  ```sh
  grep . /sys/class/drm/card?/device/boot_vga; grep -H . /sys/class/drm/card?-*/status
  ```

- `parse ... ratspace.toml` or `invalid config`: the message names the bad setting. Correct it in Home Manager.
- Programs of a detached session still run: `ratspace session list`, then `ratspace session stop desktop`.

If `physlock` does not accept your password, log in over SSH and run `sudo pkill physlock`, then `sudo physlock -L`
to permit console switching again.

## Update Ratspace

1. Change the revision in the URL of `[inputs.ratspace]` in `.tack/pins.toml`.
2. Run `tack update ratspace`.
3. Build the package. This also runs the upstream tests:

   ```sh
   nix build --no-link --impure --expr '(builtins.getFlake "git+file://${toString ./.}").pkgs.x86_64-linux.nixpkgs.ratspace'
   ```

`overlays/flake-inputs` changes the package in two ways. Check both after an update:

- `ratspace-maximize.patch` adds the `TogglePaneMaximized` action (ALT + F) and a test for it. If it does not apply,
  rebase it, or bind ALT + F to `TogglePaneFullscreen` and remove it.
- One upstream test that fails at random is ignored. Remove this when upstream corrects it.
