{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.desktop.hyprland;
  curve = name: points: {_args = [name {type = "bezier"; inherit points;}];};
in {
  config = mkIf cfg.enable {
    wayland.windowManager.hyprland.settings = {
      # One hl.config({...}) table. Nested attrsets are joined with "." by Hyprland, so
      # general."col.active_border" and general.col.active_border are the same key (stylix uses the former).
      config = {
        animations.enabled = true;

        debug.disable_logs = false;

        decoration = {
          rounding = 10;
          blur = {
            enabled = true;
            passes = 4;
            size = 5;
          };
        };

        dwindle = {
          force_split = 0;
          preserve_split = true;
        };

        general = {
          allow_tearing = true;
          border_size = 2;
          "col.active_border" = mkDefault "rgba(FF69B4FF)";
          "col.inactive_border" = mkDefault "rgb(5e6798)";
          gaps_in = 5;
          gaps_out = 20;
          layout = "master";
        };

        xwayland.force_zero_scaling = true;

        cursor.no_hardware_cursors = true;

        gestures.workspace_swipe_invert = false;

        input = {
          follow_mouse = 1;
          kb_layout = "us";
          numlock_by_default = true;
          kb_options = "caps:swapescape";
          touchpad = {
            natural_scroll = false;
            disable_while_typing = true;
            tap_to_click = true; # Lua names use "_" (hyprlang was tap-to-click)
          };
          sensitivity = 0; # -1.0 - 1.0, 0 means no modification.
        };

        master = {
          mfact = 0.55;
          new_on_top = false;
          orientation = "left";
        };

        misc = {
          disable_hyprland_logo = true;
          disable_splash_rendering = true;
          key_press_enables_dpms = true;
          mouse_move_enables_dpms = true;
          vrr = 2;
        };
      };

      # Same curves and animations as the hyprlang `bezier =` / `animation =` lines they replace.
      curve = [
        (curve "easein" [[0.47 0] [0.745 0.715]])
        (curve "myBezier" [[0.05 0.9] [0.1 1.05]])
        (curve "overshot" [[0.13 0.99] [0.29 1.1]])
        (curve "scurve" [[0.98 0.01] [0.02 0.98]])
      ];

      animation = [
        {leaf = "border"; enabled = true; speed = 10; bezier = "default";}
        {leaf = "fade"; enabled = true; speed = 10; bezier = "default";}
        {leaf = "windows"; enabled = true; speed = 5; bezier = "overshot"; style = "popin 10%";}
        {leaf = "windowsOut"; enabled = true; speed = 7; bezier = "default"; style = "popin 10%";}
        {leaf = "workspaces"; enabled = true; speed = 6; bezier = "overshot"; style = "slide";}
      ];
    };
  };
}
