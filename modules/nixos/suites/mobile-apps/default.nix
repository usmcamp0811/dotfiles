{ config
, lib
, pkgs
, ...
}: {
  options.fmf.suites.mobile-apps.enable = lib.mkEnableOption "the adaptive mobile application suite";

  config = lib.mkIf config.fmf.suites.mobile-apps.enable {
    # Contacts and Calendar share Evolution Data Server. Nautilus uses GVfs.
    services.gnome = {
      evolution-data-server.enable = true;
      gnome-online-accounts.enable = true;
      gnome-keyring.enable = true;
    };
    services.gvfs.enable = true;
    programs.dconf.enable = true;
    fmf.desktop.addons.term = {
      enable = lib.mkDefault true;
      pkg = lib.mkDefault pkgs.gnome-console;
    };

    environment.systemPackages = with pkgs; [
      authenticator
      epiphany
      gnome-contacts
      gnome-calendar
      gnome-maps
      gnome-clocks
      gnome-calculator
      nautilus
      gnome-text-editor
      gnome-secrets
      loupe
      amberol
      gnome-podcasts
      newsflash
    ];
  };
}
