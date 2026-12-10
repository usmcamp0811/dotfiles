{ options
, config
, lib
, pkgs
, ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.apps.brave;

  # Fetch bypass-paywalls extension from GitHub
  bypass-paywalls-extension = pkgs.stdenv.mkDerivation {
    pname = "bypass-paywalls-chrome-clean";
    version = "latest";

    src = pkgs.fetchFromGitHub {
      owner = "fortarch";
      repo = "bypass-paywalls-chrome-clean-magnolia1234-kiwibrowser";
      rev = "master";
      sha256 = "sha256-1usZeyQhL3vGXoCj5aRKuwyJ4W2TeDWzcXOnFGTbpZU=";
    };

    installPhase = ''
      mkdir -p $out
      cp -r * $out/
    '';
  };
in
{
  options.fmf.apps.brave = with types; {
    enable = mkBoolOpt false "Whether or not to enable Brave.";
    cac = mkBoolOpt false "Enable CAC Support";
    mobile = {
      enable = mkBoolOpt false "Whether to turn on the touch and on-screen-keyboard settings below by default (for fmf.archetypes.mobile hosts).";
      onScreenKeyboard = mkOption {
        type = bool;
        default = cfg.mobile.enable;
        defaultText = literalExpression "config.fmf.apps.brave.mobile.enable";
        description = "Use the Wayland text-input-v3 protocol, so Phosh's on-screen keyboard opens for web page text fields.";
      };
      pullToRefresh = mkOption {
        type = bool;
        default = cfg.mobile.enable;
        defaultText = literalExpression "config.fmf.apps.brave.mobile.enable";
        description = "Reload a page by pulling down at its top. Active only for touchscreen input.";
      };
    };
    commandLineArgs = mkOpt (listOf str) [ ] "Extra Brave command-line switches.";
  };

  config = mkIf cfg.enable {
    environment.systemPackages = with pkgs; [ nssTools pkcs11helper ];

    fmf.home.extraOptions = {
      programs.brave = {
        enable = true;
        package = pkgs.brave;
        # The nixpkgs wrapper already adds Wayland and --enable-wayland-ime when
        # NIXOS_OZONE_WL is set (fmf.desktop.phosh sets it).
        commandLineArgs =
          optional cfg.mobile.onScreenKeyboard "--wayland-text-input-version=3"
          # 2 = enabled for touchscreen input only, so a mouse does not trigger it.
          ++ optional cfg.mobile.pullToRefresh "--pull-to-refresh=2"
          ++ cfg.commandLineArgs;
        extensions = [
          { id = "cjpalhdlnbpafiamejdnhcphjbkeiagm"; } # uBlock Origin
          { id = "nngceckbapebfimnlniiiahkandclblb"; } # Bitwarden
          { id = "eimadpbcbfnmbkopoojfekhnkhdbieeh"; } # Dark Reader
          { id = "iaddfgegjgjelgkanamleadckkpnjpjc"; } # Auto Quality for YouTube
          { id = "dbepggeogbaibhgnhhndojpepiihcmeb"; } # Vimium
          { id = "annfbnbieaamhaimclajlajpijgkdblo"; } # Dark Theme
        ];
      };

      # Install bypass-paywalls extension unpacked
      home.file.".config/BraveSoftware/Brave-Browser/Extensions/bypass-paywalls" = {
        source = bypass-paywalls-extension;
        recursive = true;
      };
    };
    # systemd.services.installCACerts = {
    #   description = "Install CAC certificates into Chromium based Browsers";
    #   after = [ "network.target" ];
    #   wantedBy = [ "multi-user.target" ];
    #   serviceConfig = {
    #     Type = "oneshot";
    #     RemainAfterExit = "yes";
    #     ExecStart = "${installCACertsScript}";
    #   };
    # };

    fmf.services.identity.cac.enable = mkIf cfg.cac true;
  };
}
