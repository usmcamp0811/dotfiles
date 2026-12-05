{
  inputs,
  options,
  config,
  pkgs,
  lib,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.suites.public-hosting;
  generateServiceConfig = serviceName: let
    # Use the existing `lookupServiceEndpoint` function
    serviceEndpoints = lib.fmf.lookupServiceEndpoint {
      nixosConfigurations = inputs.self.nixosConfigurations;
      serviceName = serviceName;
    };
  in {
    loadBalancer.servers = serviceEndpoints;
    loadBalancer.healthCheck = {
      path = "/";
      interval = "10s";
      timeout = "5s";
    };
  };
  jsonValue = with types; let
    valueType =
      nullOr
      (oneOf [
        bool
        int
        float
        str
        (lazyAttrsOf valueType)
        (listOf valueType)
      ])
      // {
        description = "JSON value";
        emptyValue.value = {};
      };
  in
    valueType;
in {
  options.fmf.suites.public-hosting = with types; {
    enable =
      mkBoolOpt false
      "Whether or not to enable common public-hosting configuration.";
    interface = mkOpt str "eno1" "Interface to use for the LAN Instance";
    pub-ip = mkOpt str "10.8.0.42" "IP to use for the Public Instance";
    log-to-kafka =
      mkBoolOpt false "Enables the Traefik log Kafka Producer service";
    entrypoints = mkOption {
      type = jsonValue;
      default = {
        web = {address = "0.0.0.0:80";};
        metrics = {address = "0.0.0.0:58082";};
      };
      example = {web = {address = "0.0.0.0:80";};};
      description = "List of entrypoints for Traefik, mapping names to their address.";
    };

    dynamicConfigOptions = mkOption {
      type = types.attrs;
      default = {
        http.middlewares.cloudflarewarp = {
          plugin = {cloudflarewarp = {disableDefault = false;};};
        };
        # http.middlewares.fail2ban = {
        #   plugin = {
        #     fail2ban = {
        #       rules = {
        #         bantime = "3h";
        #         enabled = true;
        #         findtime = "10m";
        #         maxretry = 4;
        #       };
        #     };
        #   };
        # };
        http.routers.immich = {
          rule = "Host(`immich.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "immich";
        };

        http.services.immich = {
          loadBalancer.servers = [{url = "http://webb:13001";}];
        };

        http.routers.photos = {
          rule = "Host(`photos.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "photos";
        };

        http.services.photos = {
          loadBalancer.servers = [{url = "http://webb:13001";}];
        };
        http.routers.matomo = {
          rule = "Host(`matomo.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "matomo";
        };

        http.services.matomo = {
          loadBalancer.servers = [{url = "http://webb:16969";}];
        };
        http.routers.blog-comments = {
          rule = "Host(`remark.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "blog-comments";
        };

        http.services.blog-comments = {
          loadBalancer.servers = [{url = "http://webb:11842";}];
        };

        http.routers.blog = {
          rule = "Host(`blog.aicampground.com`) || Host(`aicampground.com`)";
          entryPoints = ["websecure"];
          service = "blog";
        };

        http.services.blog = {
          loadBalancer.servers = [
            {url = "http://reckless:28345";}
            {url = "http://daly:28345";}
            {url = "http://chesty:28345";}
            {url = "http://lucas:28345";}
          ];
        };

        http.routers.netbird = {
          rule = "Host(`netbird.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "netbird";
        };

        http.services.netbird = {
          loadBalancer.servers = [{url = "http://webb:10031";}];
          loadBalancer.healthCheck = {
            path = "/";
            interval = "10s";
            timeout = "5s";
          };
        };

        http.routers.bsky = {
          rule = "Host(`bsky.aicampground.com`) || HostRegexp(`{subdomain:[a-z0-9]+}.bsky.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "bsky";
        };

        http.services.bsky = generateServiceConfig "pds";

        http.routers.mealie = {
          rule = "Host(`mealie.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "mealie";
        };

        http.services.mealie = generateServiceConfig "mealie";

        http.routers.lemmy = {
          rule = "Host(`lemmy.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "lemmy";
        };

        http.services.lemmy = generateServiceConfig "lemmy";
        http.middlewares."authentik-headers".headers = {
          sslRedirect = true;
          browserXssFilter = true;
          stsIncludeSubdomains = true;
          stsSeconds = 31536000;
          customRequestHeaders = {
            "X-Forwarded-Proto" = "https";
            "X-Forwarded-Host" = "auth.aicampground.com";
          };
        };
        http.routers.authentik = {
          rule = "Host(`auth.aicampground.com`)";
          entryPoints = ["websecure"];
          middlewares = ["authentik-headers"];

          service = "authentik";
        };

        http.services.authentik = generateServiceConfig "authentik";

        http.routers.collabora = {
          rule = "Host(`collabora.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "collabora";
        };

        http.services.collabora = {
          loadBalancer.servers = [{url = "http://webb:19980";}];
        };

        http.routers.onlyoffice-office = {
          rule = "Host(`office.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "onlyoffice";
        };

        http.services.onlyoffice = {
          loadBalancer.servers = [{url = "http://lucas:13449";}];
        };

        http.routers.nextcloud = {
          rule = "Host(`cloud.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "nextcloud";
        };

        http.services.nextcloud = {
          loadBalancer.servers = [{url = "http://webb:13244";}];
        };

        http.routers.nix-slides = {
          rule = "Host(`nix-slides.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "nix-slides";
        };

        http.services.nix-slides = generateServiceConfig "nix-slide-website";

        http.routers.slides = {
          rule = "Host(`slides.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "slides";
        };

        http.services.slides = generateServiceConfig "nix-slide-website";

        http.routers.cfslides = {
          rule = "Host(`crystalforge.us`)";
          entryPoints = ["websecure"];
          service = "cfslides";
        };

        http.services.cfslides = generateServiceConfig "crystal-forge-website";
        # http.routers.adhoc = {
        #   rule = "Host(`adhoc.aicampground.com`)";
        #   entryPoints = [ "web" "websecure" ];
        #   service = "adhoc";
        # };

        # http.services.adhoc = {
        #   loadBalancer.servers = [{ url = "http://reckless:5000"; }];
        # };

        http.routers.aicampground = {
          rule = "Host(`matt-camp.com`)";
          entryPoints = ["websecure"];
          service = "matt-camp";
          # middlewares = ["cloudflarewarp"];
          tls.certResolver = "cloudflare";
        };

        # http.services.matt-camp = generateServiceConfig "matt-camp-website";
        http.services.matt-camp = {
          loadBalancer.servers = [
            {url = "http://reckless:4356";}
            {url = "http://mattis:4356";}
            {url = "http://lucas:4356";}
          ];
          loadBalancer.healthCheck = {
            path = "/";
            interval = "10s";
            timeout = "5s";
            scheme = "http";
            port = 4356;
          };
        };

        http.services.aicampground = {
          loadBalancer.servers = [{url = "http://lucas:4356";}];
        };

        http.routers.searx = {
          rule = "Host(`searx.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "searx";
          # middlewares = [ "cloudflarewarp" ];
        };

        http.services.searx = generateServiceConfig "searx";
        # http.services.searx = {
        #   loadBalancer.servers = [
        #     {url = "http://daly:8181";}
        #     {url = "http://chesty:3249";}
        #     {url = "http://lucas:3249";}
        #     {url = "http://reckless:3249";}
        #   ];
        #
        #   loadBalancer.healthCheck = {
        #     path = "/";
        #     interval = "10s";
        #     timeout = "5s";
        #   };
        # };

        http.middlewares.attic-headers.headers = {
          stsSeconds = 31536000;
          stsIncludeSubdomains = true;
          stsPreload = true;
          referrerPolicy = "same-origin";
        };

        http.routers.attic = {
          rule = "Host(`attic.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "attic";
          middlewares = ["attic-headers"];
        };

        http.services.attic = {
          loadBalancer = {
            servers = [{url = "http://reckless:8082";}];
            passHostHeader = true;
            responseForwarding = {
              flushInterval = "100ms";
            };
          };
        };

        http.routers.crystal-forge = {
          rule = "Host(`crystal-forge.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "crystal-forge";
        };

        http.services.crystal-forge = {
          loadBalancer.servers = [{url = "http://reckless:3444";}];
        };

        http.routers.bitwarden = {
          rule = "Host(`bw.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "bitwarden";
          # middlewares = ["cloudflarewarp"];
        };

        http.services.bitwarden = {
          loadBalancer.servers = [{url = "http://webb:8989";}];
          loadBalancer.healthCheck = {
            path = "/alive";
            interval = "10s";
            timeout = "5s";
          };
        };

        http.routers.mattermost = {
          rule = "Host(`mattermost.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "mattermost";
          # middlewares = ["cloudflarewarp"];
        };

        http.routers.mm = {
          rule = "Host(`mm.aicampground.com`)";
          entryPoints = ["websecure"];
          service = "mattermost";
          # middlewares = ["cloudflarewarp"];
        };

        http.services.mattermost = {
          loadBalancer.servers = [{url = "http://webb:8065";}];
        };
      };
      description = "The Traefik dynamic configuration for public services.";
      example = literalExpression ''
        {
          http.middlewares.cloudflarewarp = {
            plugin = { cloudflarewarp = { disableDefault = false; }; };
          };
        }
      '';
    };
  };

  config = {
    # systemd.services.vip-checker = {
    #   description = "Check VIP and Traefik health; restart keepalived and/or traefik if needed";
    #   serviceConfig = {
    #     Type = "oneshot";
    #     ExecStart = pkgs.writeShellScript "check-vip-and-traefik" ''
    #       set -euo pipefail
    #
    #       restart_keepalived=0
    #       restart_traefik=0
    #
    #       if ! ip addr show dev ${cfg.interface} | grep -q '${cfg.pub-ip}'; then
    #         echo "VIP ${cfg.pub-ip} missing on ${cfg.interface}"
    #         restart_keepalived=1
    #       fi
    #
    #       if ! ${pkgs.curl}/bin/curl --max-time 2 --silent --fail http://${cfg.pub-ip}:80/healthz >/dev/null; then
    #         echo "Traefik not healthy on ${cfg.pub-ip}:80"
    #         restart_traefik=1
    #       fi
    #
    #       if [ "$restart_keepalived" -eq 1 ]; then
    #         systemctl restart keepalived
    #       fi
    #
    #       if [ "$restart_traefik" -eq 1 ]; then
    #         systemctl restart traefik
    #       fi
    #     '';
    #   };
    # };

    # systemd.timers.vip-checker = {
    #   description = "Periodic VIP+Traefik health checker";
    #   wantedBy = ["timers.target"];
    #   timerConfig = {
    #     OnBootSec = "1min";
    #     OnUnitActiveSec = "30s";
    #   };
    # };
    fmf = {
      # kafka-producers = { traefik-logs = { enable = cfg.log-to-kafka; }; };

      services = {
        observability.prometheus.additionalScrapeConfigs = [
          {
            job_name = "pub-traefik-monitor";
            static_configs = [{targets = ["${cfg.pub-ip}:58082"];}];
          }
        ];
        web.searx = mkIf cfg.enable {
          enable = true;
          port = 3249;
        };
        networking.traefik = mkIf cfg.enable {
          enable = true;
          insecure = true;
          entrypoints = cfg.entrypoints;
          domains = ["aicampground.com" "matt-camp.com" "crystalforge.us"];
          dynamicConfigOptions = cfg.dynamicConfigOptions;
        };

        networking.keepalived = mkIf cfg.enable {
          enable = true;
          instances = {
            "pub-campground" = {
              interface = cfg.interface;
              ips = [cfg.pub-ip];
              state = "MASTER";
              priority = 50;
              virtualRouterId = 51;
            };
          };
        };
      };
    };
  };
}
