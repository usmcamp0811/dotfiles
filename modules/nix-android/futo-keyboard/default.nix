# FUTO Keyboard for nix-android devices. See README.md.
{
  config,
  lib,
  ...
}: let
  cfg = config.fmf.apps.futo-keyboard;
  package = "org.futo.inputmethod.latin";
  # <service android:name=".LatinIME"> in the keyboard's AndroidManifest.xml.
  component = "${package}/.LatinIME";
  # Voice input records through this permission.
  microphone = "android.permission.RECORD_AUDIO";
in {
  options.fmf.apps.futo-keyboard = {
    enable = lib.mkEnableOption "FUTO Keyboard, installed from FUTO's own F-Droid repository";
    defaultInputMethod = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Enable FUTO Keyboard as an input method and select it as the default. Other input methods stay enabled.";
    };
    voiceInput = lib.mkOption {
      type = lib.types.nullOr lib.types.bool;
      default = null;
      description = ''
        Microphone access for the keyboard's built-in voice input. null leaves it to the user;
        false revokes android.permission.RECORD_AUDIO, which turns voice input off;
        true grants it.
      '';
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      # FUTO publishes this repository and its fingerprint at https://app.futo.org/fdroid/repo/index.html.
      # Its APKs are signed by FUTO (not by F-Droid), with the same key as the GitHub releases.
      # Other FUTO-published apps (for example Immich) can be added to this repository's packages.
      apps.fdroid.repos.futo = {
        url = "https://app.futo.org/fdroid/repo";
        fingerprint = "39d47869d29cbfce4691d9f7e6946a7b6d7e6ff4883497e6e675744ecdfa6d6d";
        packages = [package];
      };
    }
    (lib.mkIf cfg.defaultInputMethod {
      android.inputMethod = {
        enabled = [component];
        default = component;
      };
    })
    (lib.mkIf (cfg.voiceInput == true) {
      android.permissions.${package}.grant = [microphone];
    })
    (lib.mkIf (cfg.voiceInput == false) {
      android.permissions.${package}.revoke = [microphone];
    })
  ]);
}
