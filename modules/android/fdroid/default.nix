{
  config,
  lib,
  pkgs,
  ...
}: {
  options.fmf.android.fdroid.enable = lib.mkEnableOption "preloading the ordinary F-Droid client";

  config = lib.mkIf config.fmf.android.fdroid.enable {
    # Robotnix's apps.fdroid also installs the privileged extension. Use its
    # pinned APK directly so installs still go through Android's consent UI.
    fmf.android.apps.FDroid = let
      versionCode = "1023051";
    in
      pkgs.fetchurl {
        urls = [
          "https://f-droid.org/repo/org.fdroid.fdroid_${versionCode}.apk"
          "https://f-droid.org/archive/org.fdroid.fdroid_${versionCode}.apk"
        ];
        hash = "sha256-HfzkJpCBaT8QNQ26vSaZGlnXwruB+HDeVOWxE/R4W3o=";
      };
    apps.prebuilt.FDroid.usesOptionalLibraries = [
      "androidx.window.extensions"
      "androidx.window.sidecar"
    ];
    assertions = [
      {
        assertion = !config.apps.fdroid.enable;
        message = "Do not enable both fmf.android.fdroid and Robotnix apps.fdroid (privileged extension).";
      }
    ];
  };
}
