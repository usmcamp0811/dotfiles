{
  lib,
  config,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.virtualization.busybox;
in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.virtualization.busybox = with types; {
    enable = mkBoolOpt false "Enable busybox;";
  };

  config =
    mkIf cfg.enable {environment.systemPackages = with pkgs; [busybox];};
}
