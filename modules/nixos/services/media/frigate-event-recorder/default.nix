{
  lib,
  config,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.media.frigate-event-recorder;

  # One name for the database, its owning role and the service's system user: peer authentication
  # over the local socket maps the system user to the role of the same name (no database password),
  # and NixOS's ensureDBOwnership needs the role and database names to be equal.
  user = "frigate_events";
  database = user;

  # vault-agent renders file secrets into the private /tmp that the unit shares with its sidecar.
  caFile = "/tmp/detsys-vault/nats-ca.pem";

  dataField = field:
    if cfg.kvVersion == "v2"
    then ''(index .Data.data "${field}")''
    else ''(index .Data "${field}")'';

  # Read by the program (packages/frigate-event-recorder/src/frigate_event_recorder/main.py).
  configFile = pkgs.writeText "frigate-event-recorder.json" (builtins.toJSON {
    nats = {
      inherit (cfg.nats) url user;
      caFile =
        if cfg.nats.caVaultPath != null
        then caFile
        else null;
    };
    database.conninfo = "dbname=${database} user=${user} host=${cfg.databaseSocketDir}";
    inherit (cfg) speedUnit minTravelPixels timeZone;
    cameras = mapAttrs (_: cam: {inherit (cam) rightToLeft leftToRight companionOf;}) cfg.cameras;
  });
in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.media.frigate-event-recorder = with types; {
    enable = mkEnableOption "frigate-event-recorder: store Frigate tracked objects from NATS JetStream in a local PostgreSQL database";
    package = mkOpt package pkgs.fmf.frigate-event-recorder "frigate-event-recorder package.";

    nats = {
      url = mkOption {
        type = str;
        example = "tls://nats.lan.example.com:4222";
        description = "NATS server URL.";
      };
      user = mkOpt str "frigate-event-recorder" "NATS user. It needs the JetStream permissions listed in this module's README.";
      vault-path = mkOption {
        type = str;
        example = "secret/example/nats-frigate-event-recorder";
        description = "Logical Vault KV path holding the NATS password.";
      };
      passwordField = mkOpt str "password" "Field of the Vault KV secret (nats.vault-path) holding the NATS password.";
      caVaultPath = mkOpt (nullOr str) null "Vault path whose `certificate` field is the CA of the NATS server certificate, for example `nats-pki/cert/ca`. Null: the system trust store.";
    };

    databaseSocketDir = mkOpt str "/run/postgresql" "Directory of the local PostgreSQL socket. The database frigate_events and its owner role frigate_events are created on that server.";

    speedUnit = mkOpt (enum ["mph" "kph"]) "kph" "Unit Frigate reports speeds in: mph with Frigate's ui.unit_system = imperial, kph with metric (Frigate's default). Stored with each speed.";
    minTravelPixels = mkOpt ints.positive 50 "Minimum horizontal travel, in detect-stream pixels, before an object gets a direction.";
    timeZone = mkOpt str (if config.time.timeZone != null then config.time.timeZone else "UTC") "Default time zone of the frigate_events database: it decides where a day starts in the reporting views.";

    cameras = mkOpt (attrsOf (submodule {
      options = {
        rightToLeft = mkOpt str "right_to_left" "Direction name for objects moving from the right to the left of this camera's picture (for example northbound).";
        leftToRight = mkOpt str "left_to_right" "Direction name for objects moving from the left to the right of this camera's picture (for example southbound).";
        companionOf = mkOpt (nullOr str) null "Camera that this one is a second view of (for example the fixed lens of a dual-lens PTZ camera). Its events are recorded for their images and matched to that camera's objects, but not counted.";
      };
    })) {} "Direction names and role per Frigate camera (attribute name = camera ID). Cameras not listed use right_to_left and left_to_right.";

    weather = {
      enable = mkEnableOption "storing the hourly weather in the same database every day, in weather.hourly, to compare it with the recorded objects";
      latitude = mkOption {
        type = str;
        example = "52.52";
        description = "Latitude of the cameras, in degrees. It is sent to open-meteo.com: two decimals are enough.";
      };
      longitude = mkOption {
        type = str;
        example = "13.41";
        description = "Longitude of the cameras, in degrees.";
      };
    };

    kvVersion = mkOpt (enum ["v1" "v2"]) "v2" "Vault KV version.";
    role-id = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.role-id or "/var/lib/vault/frigate-event-recorder/role-id") "Absolute path to the Vault AppRole role-id file.";
    secret-id = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.secret-id or "/var/lib/vault/frigate-event-recorder/secret-id") "Absolute path to the Vault AppRole secret-id file.";
    vault-address = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.address or "https://vault.lan.example.com") "Vault server address.";
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = config.services.postgresql.enable;
        message = "fmf.services.media.frigate-event-recorder needs PostgreSQL on this host (services.postgresql or fmf.services.databases.postgresql).";
      }
      {
        assertion = all (cam: cam.companionOf == null || (cfg.cameras.${cam.companionOf}.companionOf or null) == null) (attrValues cfg.cameras);
        message = "fmf.services.media.frigate-event-recorder.cameras: companionOf must name a camera that is not a companion itself.";
      }
    ];

    users.users.${user} = {
      isSystemUser = true;
      group = user;
      description = "frigate-event-recorder service";
    };
    users.groups.${user} = {};

    services.postgresql = {
      ensureDatabases = [database];
      ensureUsers = [
        {
          name = user;
          ensureDBOwnership = true;
        }
      ];
      # Explicit, so the recorder still connects when the host's pg_hba rules end in a reject.
      authentication = mkBefore "local ${database} ${user} peer";
    };

    systemd.services.frigate-event-recorder = {
      description = "Store Frigate tracked objects from NATS JetStream in PostgreSQL";
      wantedBy = ["multi-user.target"];
      after = ["network-online.target" "postgresql.service"];
      wants = ["network-online.target"];
      requires = ["postgresql.service"];
      serviceConfig = {
        ExecStart = "${getExe cfg.package} --config ${configFile}";
        User = user;
        Group = user;
        # Any database or NATS error exits; the unacknowledged message is delivered again after the restart.
        Restart = "always";
        RestartSec = 10;
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateDevices = true;
        # PrivateUsers would hide the vault-agent sidecar's file ownership (same as fmf.services.data.nats).
        PrivateUsers = false;
      };
    };

    systemd.services.frigate-event-weather = mkIf cfg.weather.enable {
      description = "Store the hourly weather next to the recorded Frigate objects";
      after = ["network-online.target" "postgresql.target"];
      wants = ["network-online.target"];
      requires = ["postgresql.target"];
      startAt = "04:10";
      environment = {
        LATITUDE = cfg.weather.latitude;
        LONGITUDE = cfg.weather.longitude;
        PGHOST = cfg.databaseSocketDir;
      };
      serviceConfig = {
        Type = "oneshot";
        ExecStart = getExe (pkgs.writeShellApplication {
          name = "frigate-event-weather";
          runtimeInputs = [pkgs.coreutils pkgs.curl pkgs.jq config.services.postgresql.package];
          text = readFile ./store-weather.sh;
        });
        User = user;
        Group = user;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
      };
    };
    systemd.timers.frigate-event-weather = mkIf cfg.weather.enable {timerConfig.Persistent = true;};

    fmf.services.identity.vault-agent = {
      enable = true;
      services.frigate-event-recorder = {
        settings = {
          vault.address = cfg.vault-address;
          auto_auth.method = [
            {
              type = "approle";
              config = {
                role_id_file_path = cfg.role-id;
                secret_id_file_path = cfg.secret-id;
                remove_secret_id_file_after_reading = false;
              };
            }
          ];
        };
        # Use a password without quotes or backslashes (for example hex): systemd reads this file as an EnvironmentFile.
        secrets.environment.templates.nats.text = ''
          {{ with secret "${cfg.nats.vault-path}" }}
          NATS_PASSWORD={{ ${dataField cfg.nats.passwordField} }}
          {{ end }}
        '';
        secrets.file.files."nats-ca.pem" = mkIf (cfg.nats.caVaultPath != null) {
          text = ''
            {{ with secret "${cfg.nats.caVaultPath}" }}{{ .Data.certificate }}{{ end }}
          '';
        };
      };
    };
  };
}
