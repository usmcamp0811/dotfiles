{ config
, lib
, pkgs
, ...
}:
let
  cfg = config.fmf.desktop.phosh;
  session = pkgs.writeShellScript "start-phosh" ''
    export XDG_CURRENT_DESKTOP=Phosh:GNOME
    export XDG_SESSION_DESKTOP=phosh
    export XDG_SESSION_TYPE=wayland
    # Phosh passes this command to Phoc, whose session PATH need not include it.
    export PHOSH_SESSION_BIN=${pkgs.gnome-session}/bin/gnome-session
    exec ${lib.getExe config.services.desktopManager.phosh.package}
  '';
in
{
  options.fmf.desktop.phosh.enable = lib.mkEnableOption "the Phosh mobile Wayland desktop";

  config = lib.mkIf cfg.enable {
    services.desktopManager.phosh.enable = true;
    # The pinned NixOS module otherwise starts an unauthenticated session on tty1.
    # Reuse its session package, Phoc configuration, portals, PAM and OSK.
    systemd.services.phosh = {
      enable = false;
      # NixOS evaluates serviceConfig even for disabled units. Discard the
      # upstream ExecStart and credentials instead of assigning an autologin user.
      serviceConfig = lib.mkForce { };
    };
    services.displayManager.defaultSession = "phosh";
    services.greetd = {
      enable = true;
      useTextGreeter = true;
      settings.default_session.command = "${lib.getExe pkgs.tuigreet} --cmd ${session}";
    };

    # Phosh uses GNOME session infrastructure, but not the GNOME desktop or
    # the GNOME core bundles (remote desktop, media sharing, indexing, etc.).
    services.gnome = {
      core-shell.enable = lib.mkForce false;
      core-os-services.enable = lib.mkForce false;
      glib-networking.enable = true;
      gnome-keyring.enable = true;
      gnome-settings-daemon.enable = true;
    };
    systemd.packages = [ pkgs.gnome-session ];
    # gnome-session reads phosh.session from XDG_DATA_DIRS. GNOME's core-os-services
    # links all of /share; with it disabled, link only the session definitions.
    environment.pathsToLink = [ "/share/gnome-session" ];
    environment.systemPackages = [ pkgs.adwaita-icon-theme pkgs.phosh-mobile-settings pkgs.wlr-randr ];

    # Phoc runs without XWayland by default, so Chromium and Electron apps must use
    # Wayland. nixpkgs' wrappers read this to add --ozone-platform-hint=auto and the
    # Wayland input method (on-screen keyboard).
    environment.sessionVariables.NIXOS_OZONE_WL = lib.mkDefault "1";

    hardware.graphics.enable = lib.mkDefault true;
    hardware.bluetooth.enable = lib.mkDefault true;
    i18n.inputMethod.enable = true;
    programs.dconf.enable = true;
    services.upower.enable = lib.mkDefault true;
    security.polkit.enable = true;
    security.rtkit.enable = true;
    # greetd includes login's PAM stack, which the keyring module configures.
    services.pipewire = {
      enable = lib.mkDefault true;
      alsa.enable = lib.mkDefault true;
      pulse.enable = lib.mkDefault true;
    };
    fmf.hardware.networking.enable = lib.mkDefault true;
    networking.modemmanager.enable = lib.mkOverride 900 false;
  };
}
