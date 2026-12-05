{ lib
, config
, ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.storage.file-share;
in
(import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.storage.file-share = with types; {
    enable = mkBoolOpt false "Enable file-share;";
    port = mkOpt int 8380 "Port to listen on";
  };

  config = mkIf cfg.enable {
    services.nginx = {
      enable = true;
      virtualHosts."localhost" = {
        listen = [
          {
            addr = "0.0.0.0";
            port = cfg.port;
          }
        ];
        root = "/export/share";
        locations."/".extraConfig = ''
          autoindex on;
        '';
      };
    };
  };
}
