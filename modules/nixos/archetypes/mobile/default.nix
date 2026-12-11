{ config
, lib
, ...
}:
let
  cfg = config.fmf.archetypes.mobile;
in
{
  options.fmf.archetypes.mobile = {
    enable = lib.mkEnableOption "the mobile NixOS archetype";
    desktop = lib.mkOption {
      type = lib.types.enum [ "phosh" "plasma-mobile" ];
      default = "phosh";
      description = "Mobile desktop environment to use.";
    };
  };

  config = lib.mkIf cfg.enable {
    fmf.desktop.${cfg.desktop}.enable = true;
    fmf.suites.mobile-apps.enable = lib.mkDefault true;
  };
}
