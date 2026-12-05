{
  lib,
  config,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.identity.cac;
in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.identity.cac = with types; {
    enable = mkBoolOpt false "Enable CAC Support;";
  };

  config = mkIf cfg.enable {
    environment.systemPackages = with pkgs; [pcsclite opensc ccid];

    services.pcscd.enable = true;
  };
}
