{
  lib,
  config,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.productivity.dawarich;
  vaultCfg = config.fmf.services.identity.vault-agent.settings.vault;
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

    oidc = {
      enable = mkBoolOpt false ''
        Sign in with an OpenID Connect provider (for example Authentik). The
        client ID and secret come from Vault through vault-agent, so the host
        must enable `fmf.services.identity.vault-agent`.
      '';

      issuer = mkOption {
        type = str;
        example = "https://auth.example.com/application/o/dawarich/";
        description = "OIDC issuer URL. Dawarich reads the provider's endpoints from its discovery document.";
      };

      providerName = mkOpt str "Single sign-on" "Label of the sign-in button.";

      vaultPath = mkOption {
        type = str;
        example = "secret/example/dawarich";
        description = ''
          KV v2 path in Vault with the keys `OIDC_CLIENT_ID` and
          `OIDC_CLIENT_SECRET`.
        '';
      };
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = !cfg.oidc.enable || config.fmf.services.identity.vault-agent.enable;
        message = "fmf.services.productivity.dawarich.oidc needs fmf.services.identity.vault-agent.enable: the client ID and secret come from Vault.";
      }
    ];

    # The upstream module creates the PostGIS database, the Redis server, the
    # nginx virtual host and the secret key base (in /var/lib/dawarich/secrets).
    services.dawarich = {
      enable = true;
      localDomain = cfg.domain;
      configureNginx = true;
      database.createLocally = true;
      redis.createLocally = true;
      environment =
        {
          APPLICATION_HOSTS =
            concatStringsSep "," (["127.0.0.1" "::1" cfg.domain] ++ cfg.extraDomains);
        }
        // optionalAttrs cfg.oidc.enable {
          OIDC_ISSUER = cfg.oidc.issuer;
          OIDC_PROVIDER_NAME = cfg.oidc.providerName;
          # The provider returns users to `domain`. Register exactly this URI at the provider.
          OIDC_REDIRECT_URI = "https://${cfg.domain}/users/auth/openid_connect/callback";
        };
    };

    # Only the web service handles sign-in, so only it receives the client
    # credentials. vault-agent renders them into an environment file under
    # /run/keys and starts dawarich-web after the file exists.
    fmf.services.identity.vault-agent.services.dawarich-web = mkIf cfg.oidc.enable {
      settings = {
        vault.address = vaultCfg.address;
        auto_auth.method = [
          {
            type = "approle";
            config = {
              role_id_file_path = vaultCfg.role-id;
              secret_id_file_path = vaultCfg.secret-id;
              remove_secret_id_file_after_reading = false;
            };
          }
        ];
      };
      secrets.environment.templates.oidc.text = ''
        {{ with secret "${cfg.oidc.vaultPath}" }}
        OIDC_CLIENT_ID={{ .Data.data.OIDC_CLIENT_ID }}
        OIDC_CLIENT_SECRET={{ .Data.data.OIDC_CLIENT_SECRET }}
        {{ end }}
      '';
    };

    # TLS ends at the reverse proxy, so nginx receives plain HTTP. nixpkgs'
    # recommended proxy headers send `X-Forwarded-Proto $scheme` (http), and
    # Rails then rejects every HTTPS form post: "HTTP Origin header
    # (https://...) didn't match request.base_url (http://...)", status 422,
    # and the sign-in page only reloads. Keep the scheme that the reverse proxy
    # sends; use nginx's own scheme only when the header is missing.
    services.nginx.appendHttpConfig = ''
      map $http_x_forwarded_proto $dawarich_forwarded_proto {
        default $http_x_forwarded_proto;
        "" $scheme;
      }
    '';

    services.nginx.virtualHosts.${cfg.domain} = {
      serverAliases = cfg.extraDomains;
      listen = [
        {
          addr = "0.0.0.0";
          port = cfg.port;
        }
      ];
      # Same headers as nixpkgs' recommendedProxySettings, except X-Forwarded-Proto (see above).
      locations."@proxy" = {
        recommendedProxySettings = mkForce false;
        extraConfig = ''
          proxy_set_header Host $host;
          proxy_set_header X-Real-IP $remote_addr;
          proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          proxy_set_header X-Forwarded-Proto $dawarich_forwarded_proto;
          proxy_set_header X-Forwarded-Host $host;
          proxy_set_header X-Forwarded-Server $hostname;
        '';
      };
    };

    networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall [cfg.port];
  };
}
