{
  lib,
  config,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.productivity.dawarich;
in {
  options.fmf.services.productivity.dawarich = with types; {
    enable = mkBoolOpt false "Enable Dawarich, a self-hosted location history service.";

    domain = mkOption {
      type = str;
      example = "dawarich.example.com";
      description = ''
        Main domain that serves Dawarich. Dawarich uses it to build links, and
        Rails accepts requests only for this domain and `extraDomains`.
      '';
    };

    extraDomains = mkOpt (listOf str) [] ''
      More domains that serve the same instance, for example a LAN-only name
      in front of a second reverse proxy. Rails rejects requests for a domain
      that is not `domain` or in this list.
    '';

    port = mkOpt port 8484 ''
      TCP port of the local nginx, on all addresses. Point your reverse proxy
      (for example Traefik) here. nginx serves the static files and forwards
      the rest, including websockets, to Puma on a Unix socket.
    '';

    openFirewall = mkBoolOpt false "Open `port` in the firewall.";
  };

  config = mkIf cfg.enable {
    # The upstream module creates the PostGIS database, the Redis server, the
    # nginx virtual host and the secret key base (in /var/lib/dawarich/secrets).
    services.dawarich = {
      enable = true;
      localDomain = cfg.domain;
      configureNginx = true;
      database.createLocally = true;
      redis.createLocally = true;
      environment.APPLICATION_HOSTS =
        concatStringsSep "," (["127.0.0.1" "::1" cfg.domain] ++ cfg.extraDomains);
    };

    services.nginx.virtualHosts.${cfg.domain} = {
      serverAliases = cfg.extraDomains;
      listen = [
        {
          addr = "0.0.0.0";
          port = cfg.port;
        }
      ];
    };

    networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall [cfg.port];
  };
}
