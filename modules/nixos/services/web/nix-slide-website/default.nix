{
  lib,
  config,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.web.nix-slide-website;
in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.web.nix-slide-website = with types; {
    enable = mkBoolOpt false "Enable serving the Nix Slidev deck via Nginx.";
    port = mkOpt int 4396 "Port to listen on.";
    domain = mkOpt str "nix-slides.aicampground.com" "Domain name to serve slides from.";
  };
  config = mkIf cfg.enable {
    networking.firewall.allowedTCPPorts = [cfg.port];
    services.nginx = {
      enable = true;
      virtualHosts.${cfg.domain} = {
        listen = [
          {
            addr = "0.0.0.0";
            port = cfg.port;
          }
        ];
        root = "${pkgs.fmf.nix-slide-deck}";
        extraConfig = ''
          # Include default MIME types
          include ${pkgs.nginx}/conf/mime.types;

          # Explicitly set MIME types for JavaScript modules
          location ~* \.(js|mjs)$ {
            add_header Content-Type "application/javascript; charset=utf-8";
            try_files $uri =404;
          }

          # Main location block
          location / {
            try_files $uri $uri/ /index.html;
          }
        '';
      };
    };
  };
}
