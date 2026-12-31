# Key bindings that follow ../hyperland/binds.nix. README.md lists the differences.
#
# Ratspace puts one leader modifier in front of every shortcut, and only accepts characters, F-keys and
# navigation keys. So:
#   - ALT shortcuts are the same as in Hyprland.
#   - SUPER shortcuts need ALT too: SUPER + L becomes SUPER + ALT + L.
#   - Print and the media keys cannot be bound. ALT + F-key replaces them.
#   - Ratspace's own features are on SUPER + ALT + <their default Ratspace key>.
{
  config,
  lib,
  pkgs,
  ...
}:
with lib; let
  cfg = config.fmf.desktop.ratspace;
  leader = "alt";

  # Each helper takes the extra modifiers ("" or e.g. "super|shift") and the key.
  bind = with_: key: action: {
    inherit key action;
    "with" = with_;
  };
  exec = with_: key: command: bind with_ key "Exec" // {inherit command;};
  component = with_: key: name: bind with_ key "ToggleComponent" // {component = name;};

  playerctl = getExe pkgs.playerctl;
  volume = change: ["wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" change];

  # A floating terminal that stands in for a Hyprland special workspace. The popup closes on the second press,
  # but its tmux session keeps running. -A -D moves the session here when it is open on another tab.
  tmux = getExe pkgs.tmux;
  scratchpad = with_: name:
    bind with_ "`" "ExecPopup" // {command = [tmux "-L" "ratspace" "new-session" "-A" "-D" "-s" name];};
in {
  config = mkIf cfg.enable {
    fmf.desktop.ratspace.settings.bindings = {
      # The leader is also the modifier for dragging panes with the mouse.
      space.leader = leader;
      resize.leader = leader;
      move.leader = leader;

      multiplexer = {
        inherit leader;
        keys =
          [
            # App launchers
            (bind "" "Enter" "SpawnTerminal")
            (exec "super" "Enter" [(getExe pkgs.kitty) "tmux"])
            (bind "super|shift" "Enter" "ExecPopup" // {command = ["sh" "-c" ''exec "$SHELL"''];})
            (bind "shift" "q" "ClosePane")
            (exec "" "b" [(getExe pkgs.brave)])
            (exec "" "e" ["wl-emoji-picker"])
            (exec "" "d" ["wofi" "--show" "drun" "--prompt" "search" "--allow-images" "--insensitive"])
            (component "" "n" "notifications")
            (component "" "v" "clipboard")

            # System
            (exec "super" "l" ["/run/wrappers/bin/physlock"])
            # Log out, and stop the scratchpads. "desktop" is the session that modules/nixos/desktop/ratspace
            # starts; $RATSPACE_SESSION is not usable because `ratspace reload` removes it.
            (exec "super|ctrl" "l" ["sh" "-c" "${tmux} -L ratspace kill-server; ratspace session stop desktop"])

            # Scratchpads (Hyprland special workspaces)
            (scratchpad "" "inactive")
            (scratchpad "super" "scratchpad")

            # Layout
            (bind "super" "v" "ToggleFloatingPane")
            (bind "" "Tab" "CycleLayout")
            (bind "super" "m" "CycleLayout")
            (bind "" "f" "TogglePaneMaximized") # added by overlays/flake-inputs/ratspace-maximize.patch
            (bind "shift" "f" "TogglePaneFullscreen")

            # Panes
            (bind "" "h" "FocusLeft")
            (bind "" "l" "FocusRight")
            (bind "" "k" "FocusUp")
            (bind "" "j" "FocusDown")
            (bind "shift" "h" "MoveLeft")
            (bind "shift" "l" "MoveRight")
            (bind "shift" "k" "MoveUp")
            (bind "shift" "j" "MoveDown")

            # Tabs (Hyprland workspaces)
            (bind "ctrl" "Right" "NextTab")
            (bind "ctrl" "Left" "PreviousTab")

            # Media keys, in the order printed on a Framework keyboard's F-keys
            (exec "" "F1" ["wpctl" "set-mute" "@DEFAULT_AUDIO_SINK@" "toggle"])
            (exec "" "F2" (volume "2.5%-"))
            (exec "" "F3" (volume "2.5%+"))
            (exec "" "F4" [playerctl "previous"])
            (exec "" "F5" [playerctl "play-pause"])
            (exec "" "F6" [playerctl "next"])
            (exec "" "F7" ["brightnessctl" "set" "5%-"])
            (exec "" "F8" ["brightnessctl" "set" "5%+"])
            (component "" "F11" "window-capture") # instead of Print

            # Ratspace's own features
            (bind "" "Shift" "ShowBar")
            (bind "super" "t" "NewTab")
            (bind "super" "x" "CloseTab")
            (bind "super" "w" "CloseWindow")
            (bind "super" "z" "ToggleTerminalFocus")
            (component "super" "c" "picker")
            (bind "super" "Space" "ToggleSpace")
            (bind "super" "r" "ResizeMode")
            (bind "super" "p" "TogglePin")
            (bind "super" "e" "EditScrollback")
            (bind "super" "a" "NextAttention")
            (bind "super|shift" "a" "ReturnFromAttention")
            (bind "super" "d" "Detach")
            (bind "super" "=" "IncreaseFontSize")
            (bind "super" "-" "DecreaseFontSize")
            (bind "super" "0" "ResetFontSize")
          ]
          # ALT + n = go to tab n, ALT + SHIFT + n = move the pane there and follow it. Ratspace has no tab 10.
          ++ concatMap (n: [
            (bind "" (toString n) "Tab${toString n}")
            (bind "shift" (toString n) "MovePaneToTab${toString n}")
          ]) (range 1 9);
      };
    };
  };
}
