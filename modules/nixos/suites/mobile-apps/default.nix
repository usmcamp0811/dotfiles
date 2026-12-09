{ config
, lib
, pkgs
, ...
}:
let
  # Backport PyKCS11 3c1bec64 (SWIG 4.5 removed the PyInt_FromLong alias).
  # Keep the workaround local to Secrets and only for the affected release.
  secrets = pkgs.gnome-secrets.overridePythonAttrs (old: {
    dependencies = map
      (dep:
        if (dep.pname or null) == "pykcs11" && dep.version == "1.5.18" then
          dep.overridePythonAttrs
            (attrs: {
              postPatch = (attrs.postPatch or "") + ''
                substituteInPlace src/pykcs11.i \
                  --replace-fail 'PyInt_FromLong' 'PyLong_FromLong'
              '';
            })
        else dep)
      old.dependencies;
  });
in
{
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
      secrets
      loupe
      amberol
      gnome-podcasts
      newsflash
    ];
  };
}
