{
  config,
  lib,
  ...
}: {
  options.fmf.archetypes.phone.enable = lib.mkEnableOption "the FMF Android phone role";

  config = lib.mkIf config.fmf.archetypes.phone.enable {
    variant = "user";
    fmf.suites.mobile.enable = true;
  };
}
