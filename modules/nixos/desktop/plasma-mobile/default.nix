{ config
, lib
, pkgs
, ...
}:
let
  cfg = config.fmf.desktop.plasma-mobile;
  kde = pkgs.kdePackages;
  # Plasma Mobile's environment manager sets KWin's on-screen keyboard to
  # /usr/share/applications/org.kde.plasma.keyboard.desktop (envmanager/config.h).
  # NixOS has no /usr/share, so without this patch the keyboard never opens.
  plasma-mobile = kde.plasma-mobile.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace envmanager/config.h \
        --replace-fail /usr/share/applications/org.kde.plasma.keyboard.desktop \
                       ${kde.plasma-keyboard}/share/applications/org.kde.plasma.keyboard.desktop
    '';
  });
  # The same command as the Exec line of the package's plasma-mobile.desktop session file.
  session = pkgs.writeShellScript "start-plasma-mobile" ''
    exec ${kde.plasma-workspace}/libexec/plasma-dbus-run-session-if-needed ${plasma-mobile}/bin/startplasmamobile
  '';
in
{
  options.fmf.desktop.plasma-mobile.enable = lib.mkEnableOption "the Plasma Mobile Wayland desktop";

  config = lib.mkIf cfg.enable {
    # Plasma Mobile is a shell for Plasma 6: it reuses KWin, plasma-workspace,
    # plasma-keyboard and the rest of the stock NixOS Plasma 6 module.
    services.desktopManager.plasma6.enable = true;
    environment.systemPackages = [ plasma-mobile ];
    services.displayManager = {
      sessionPackages = [ plasma-mobile ];
      defaultSession = "plasma-mobile";
    };
    # Same keyboard-operated greetd prompt as fmf.desktop.phosh, instead of SDDM.
    services.greetd = {
      enable = true;
      useTextGreeter = true;
      settings.default_session.command = "${lib.getExe pkgs.tuigreet} --cmd ${session}";
    };

    hardware.graphics.enable = lib.mkDefault true;
    hardware.bluetooth.enable = lib.mkDefault true;
    fmf.hardware.networking.enable = lib.mkDefault true;
    # Same as fmf.desktop.phosh: no modem daemon unless the host enables it.
    networking.modemmanager.enable = lib.mkOverride 900 false;
  };
}
