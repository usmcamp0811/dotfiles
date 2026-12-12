{ config, lib, pkgs, ... }:
let
  cfg = config.fmf.services.networking.netbird-standalone;
  state = "/var/lib/netbird-server";
  url = "https://${cfg.domain}";
  base = pkgs.writeText "netbird-server-base.json" (builtins.toJSON {
    server = {
      listenAddress = cfg.listenAddress;
      exposedAddress = "${url}:443";
      stunPorts = [ 3478 ];
      healthcheckAddress = "127.0.0.1:9000";
      dataDir = state;
      disableAnonymousMetrics = true;
      auth = {
        issuer = "${url}/oauth2";
        localAuthDisabled = cfg.disableLocalAuth;
        signKeyRefreshEnabled = true;
        cliRedirectURIs = [ "http://localhost:53000/" ];
      };
      reverseProxy = {
        trustedHTTPProxies = cfg.trustedProxies;
        trustedPeers = cfg.trustedProxies;
      };
      store.engine = "sqlite";
    };
  });
in {
  options.fmf.services.networking.netbird-standalone = {
    enable = lib.mkEnableOption "standalone combined NetBird server with an identity broker and SQLite";
    domain = lib.mkOption {
      type = lib.types.str;
      example = "netbird.example.com";
      description = "Public HTTPS hostname, without a scheme or port.";
    };
    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1:8081";
      description = "Private HTTP/h2c backend address and port. Restrict remote access to the reverse proxy.";
    };
    trustedProxies = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "127.0.0.1/32" "::1/128" ];
      description = "CIDRs of trusted reverse proxies as seen by the backend.";
    };
    disableLocalAuth = lib.mkEnableOption ''
      disabling local password login after an external identity provider is
      configured and its operator has verified owner access
    '';
  };

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = !config.fmf.services.networking.netbird.server.enable;
      message = "The standalone and legacy FMF NetBird servers cannot run together.";
    }];
    users.groups.netbird-server = {};
    users.users.netbird-server = {
      isSystemUser = true;
      group = "netbird-server";
    };

    systemd.services.netbird-server = {
      description = "NetBird management, embedded identity, signal and relay";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      # The first-owner endpoint is never routed by the public proxy. The
      # server rejects repeat setup after an owner has been created.
      environment.NB_SETUP_PAT_ENABLED = if cfg.disableLocalAuth then "false" else "true";
      path = [ pkgs.coreutils pkgs.findutils pkgs.jq pkgs.openssl ];
      preStart = ''
        umask 077
        if [ ! -s ${state}/keys ]; then
          # A missing key file beside an existing database is a restore error.
          if [ -n "$(find ${state} -mindepth 1 -maxdepth 1 ! -name keys -print -quit)" ]; then
            echo 'NetBird state exists without its keys; restore the matching keys before starting.' >&2
            exit 1
          fi
          keys=$(mktemp ${state}/.keys.XXXXXX)
          trap 'rm -f "$keys"' EXIT
          { openssl rand -base64 32; openssl rand -base64 32; openssl rand -base64 32; } > "$keys"
          mv -T "$keys" ${state}/keys
        fi
        jq --rawfile keys ${state}/keys '
          ($keys | split("\n")) as $k |
          if ([$k[0], $k[1], $k[2]] | all(type == "string" and test("^[A-Za-z0-9+/]{43}=$"))) then
            .server.authSecret = ($k[0] | rtrimstr("=")) |
            .server.auth.sessionCookieEncryptionKey = $k[1] |
            .server.store.encryptionKey = $k[2]
          else error("invalid NetBird state key file") end
        ' ${base} > /run/netbird-server/config.yaml
      '';
      serviceConfig = {
        ExecStart = "${pkgs.netbird-combined}/bin/netbird-server --config /run/netbird-server/config.yaml";
        User = "netbird-server";
        Group = "netbird-server";
        StateDirectory = "netbird-server";
        StateDirectoryMode = "0700";
        RuntimeDirectory = "netbird-server";
        RuntimeDirectoryMode = "0700";
        UMask = "0077";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        Restart = "on-failure";
      };
    };
  };
}
