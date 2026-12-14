{
  config,
  lib,
  ...
}: {
  options.fmf.android.apps = lib.mkOption {
    type = lib.types.attrsOf lib.types.path;
    default = {};
    description = ''
      APKs to preload, keyed by unique Android build module names. Use complete,
      already signed APKs from fixed-output downloads or pinned source builds.
      These apps are installed without privileged permissions or re-signing.
    '';
  };

  config.apps.prebuilt = builtins.mapAttrs (name: apk:
    assert lib.assertMsg (builtins.match "[a-zA-Z0-9_]+" name != null)
    "Invalid FMF Android app module name: ${name}. Use ASCII letters, digits and underscores."; {
      inherit apk;
      certificate = "PRESIGNED";
      privileged = false;
      privappPermissions = [];
      # Select app_prebuilt_internal.mk's validation-only path. PRESIGNED
      # alone can zipalign or rewrite an APK and invalidate v2+ signatures.
      extraConfig = "LOCAL_SDK_VERSION := current";
    })
  config.fmf.android.apps;
}
