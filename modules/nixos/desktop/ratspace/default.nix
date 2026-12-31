{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.desktop.ratspace;

  # The command the display manager runs. `open` starts the session, or returns to it when it was detached.
  sessionCommand = "${getExe pkgs.ratspace} open desktop --tty";

  startSession = pkgs.writeShellScript "ratspace-session" ''
    # fmf.desktop.hyprland sets these to Hyprland for every login shell. Without the right desktop name,
    # apps and xdg-desktop-portal use Hyprland's backends.
    export XDG_CURRENT_DESKTOP=ratspace
    export XDG_SESSION_DESKTOP=ratspace
    export XDG_SESSION_TYPE=wayland
    exec ${sessionCommand}
  '';

  # The entry in the greeter's session list.
  sessionPackage = pkgs.writeTextFile {
    name = "ratspace-session";
    destination = "/share/wayland-sessions/ratspace.desktop";
    text = ''
      [Desktop Entry]
      Name=Ratspace
      Comment=Terminal-first Wayland desktop with a built-in multiplexer
      Exec=${startSession}
      Type=Application
      DesktopNames=ratspace
    '';
    passthru.providedSessions = ["ratspace"];
  };
in {
  options.fmf.desktop.ratspace = with types; {
    enable = mkBoolOpt false "Whether or not to add the Ratspace desktop to the display manager's session list.";
  };

  config = mkIf cfg.enable {
    services.displayManager.sessionPackages = [sessionPackage];

    environment.systemPackages = with pkgs; [
      ratspace
      brightnessctl
      i3status # Ratspace's status bar
      xwayland-satellite # X11 apps; Ratspace starts it from PATH
    ];

    # Ratspace has no session-lock protocol, so swaylock cannot lock it. physlock locks the whole seat on its
    # own virtual terminal instead.
    services.physlock = {
      enable = true;
      allowAnyUser = true;
    };
    # Lock before sleep only when Ratspace is on screen. Other desktops have their own locker (swayidle).
    systemd.services.physlock.serviceConfig.ExecCondition = "${pkgs.procps}/bin/pgrep --full --exact -- '${sessionCommand}'";

    # Screen sharing goes through xdg-desktop-portal-wlr, which asks Ratspace's own picker what to share.
    xdg.portal = {
      enable = true;
      wlr = {
        enable = true;
        settings.screencast = {
          chooser_type = "simple";
          chooser_cmd = "exec \"$RATSPACE_PICKER\" portal-picker";
        };
      };
      # mkForce because fmf.desktop.hyprland forces this list; two forced lists are joined.
      extraPortals = mkForce [
        pkgs.xdg-desktop-portal-wlr
        pkgs.xdg-desktop-portal-gtk
      ];
      config.ratspace = {
        default = ["gtk"];
        "org.freedesktop.impl.portal.ScreenCast" = ["wlr"];
      };
    };
  };
}
