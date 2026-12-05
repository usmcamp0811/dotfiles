{ lib, config, ... }:
with lib;
with lib.fmf;
let cfg = config.fmf.services.networking.ntp;
in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.networking.ntp = with types; {
    enable = mkBoolOpt false "Enable CAC Support;";
  };

  config = mkIf cfg.enable {
    # networking.timeServers = options.networking.timeServers.default ++ [ "0.arch.pool.ntp.org" ];
    services.ntp.enable = true;

    networking.firewall.allowedUDPPorts = [ 123 ];
  };
}
