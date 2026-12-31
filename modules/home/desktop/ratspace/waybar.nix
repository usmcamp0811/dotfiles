# SUPER + ALT + B shows and hides waybar. Ratspace does not reserve space for a bar, so waybar covers the top of
# the panes and is not always on. It uses the modules and the style of fmf.desktop.addons.waybar.
{
  config,
  lib,
  pkgs,
  ...
}:
with lib; let
  waybar = config.programs.waybar;

  # Without the modules that need Hyprland, and without swaync: Ratspace has its own notifications.
  bar =
    filterAttrs (_: value: value != null) waybar.settings.mainBar
    // {
      modules-left = [];
      modules-right = ["group/tray" "custom/weather" "group/stats" "group/audio" "clock"];
    };
  barConfig = (pkgs.formats.json {}).generate "waybar-ratspace.json" bar;

  # Its own unit, so that it does not conflict with the waybar.service that Hyprland starts.
  toggle = pkgs.writeShellScript "ratspace-waybar" ''
    systemctl --user stop ratspace-waybar.service 2>/dev/null && exit
    exec systemd-run --user --quiet --collect --unit=ratspace-waybar \
      --setenv=WAYLAND_DISPLAY --setenv=XDG_CURRENT_DESKTOP --setenv=PATH \
      ${getExe waybar.package} --config ${barConfig}
  '';
in {
  config = mkIf (config.fmf.desktop.ratspace.enable && config.fmf.desktop.addons.waybar.enable) {
    fmf.desktop.ratspace.settings.bindings.multiplexer.keys = [
      {
        key = "b";
        "with" = "super";
        action = "Exec";
        command = ["${toggle}"];
      }
    ];
  };
}
