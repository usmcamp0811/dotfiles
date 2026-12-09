{ config
, lib
, ...
}: {
  options.fmf.services.virtualization.waydroid.enable = lib.mkEnableOption "the optional Waydroid Android container";

  config = lib.mkIf config.fmf.services.virtualization.waydroid.enable {
    virtualisation.waydroid.enable = true;
  };
}
