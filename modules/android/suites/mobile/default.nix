{
  config,
  lib,
  ...
}: {
  options.fmf.suites.mobile.enable = lib.mkEnableOption "the base Android mobile app suite";

  config = lib.mkIf config.fmf.suites.mobile.enable {
    fmf.android.fdroid.enable = true;
  };
}
