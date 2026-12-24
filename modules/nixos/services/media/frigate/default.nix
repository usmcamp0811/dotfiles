{
  lib,
  config,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.media.frigate;

  # Fixed in the nixpkgs package (frigate/const.py is patched to it): database, recordings,
  # clips and exports all live here, and nginx serves /recordings, /clips and /exports from it.
  stateDir = "/var/lib/frigate";
  bindStorage = cfg.storageDir != stateDir;

  # Frigate substitutes {FRIGATE_*} environment variables into camera input paths at runtime,
  # so the password reaches the stream URL without entering the Nix store.
  passwordVar = name: "FRIGATE_${toUpper (replaceStrings ["-"] ["_"] name)}_PASSWORD";

  dataField = field:
    if cfg.kvVersion == "v2"
    then ''(index .Data.data "${field}")''
    else ''(index .Data "${field}")'';

  cameraModule = types.submodule ({name, ...}: {
    options = with types; {
      host = mkOption {
        type = str;
        description = "Camera address (IP or DNS name).";
      };
      port = mkOpt port 554 "Camera RTSP port.";
      username = mkOpt str "admin" "Camera login user (not secret).";
      passwordField = mkOpt str "${name}_password" "Field of the Vault KV secret (vault-path) holding this camera's password.";
      recordStream = mkOpt str "h264Preview_01_main" "RTSP path of the full-resolution stream, recorded. Reolink H.265 models use h265Preview_01_main.";
      detectStream = mkOpt str "h264Preview_01_sub" "RTSP path of the low-resolution stream, used for object detection.";
      settings = mkOpt attrs {} "Extra Frigate settings for this camera, merged over the generated ones. No credentials.";
    };
  });

  cameraUrl = name: cam: "rtsp://${cam.username}:{${passwordVar name}}@${cam.host}:${toString cam.port}/";

  cameraSettings = name: cam:
    recursiveUpdate {
      ffmpeg.inputs = [
        {
          path = cameraUrl name cam + cam.recordStream;
          roles = ["record"];
        }
        {
          path = cameraUrl name cam + cam.detectStream;
          roles = ["detect"];
        }
      ];
      detect.enabled = true;
      record.enabled = true;
    }
    cam.settings;

  # vault-agent renders file secrets into the private /tmp that the frigate unit shares with its sidecar.
  mqttCaFile = "/tmp/detsys-vault/mqtt-ca.pem";

  mqttSettings = {
    enabled = true;
    inherit (cfg.mqtt) host port user;
    # Frigate substitutes {FRIGATE_*} environment variables in the MQTT password too.
    password = "{FRIGATE_MQTT_PASSWORD}";
  };
in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.media.frigate = with types; {
    enable = mkEnableOption "Frigate NVR";
    # fmf's taglib override (overlays/overrides) changes opencv, so pkgs.frigate builds openvino
    # from source (hours). nixpkgs' own frigate at the same revision is in cache.nixos.org.
    package = mkOption {
      type = package;
      default = (import pkgs.path {inherit (pkgs.stdenv.hostPlatform) system;}).frigate;
      defaultText = literalExpression "(import pkgs.path { system = ...; }).frigate  # without fmf's overlays";
      description = "Frigate package.";
    };
    hostname = mkOpt str "frigate" "nginx server_name of the Frigate UI. Keep it unique: a name another site uses would merge Frigate's locations into that site.";
    port = mkOpt port 8971 "Port of the Frigate UI. Frigate's own login is enforced on it.";
    openFirewall = mkBoolOpt false "Open the UI port.";
    storageDir = mkOpt str stateDir "Where Frigate keeps its database, recordings, clips and exports. Any other path is bind-mounted onto ${stateDir} (the package fixes that path).";

    cameras = mkOpt (attrsOf cameraModule) {} "RTSP cameras (Reolink stream paths by default). The attribute name is the Frigate camera name.";

    retain = {
      continuous = mkOpt ints.unsigned 0 "Days to keep all recordings (0 = only keep motion/alerts/detections).";
      motion = mkOpt ints.unsigned 7 "Days to keep recordings that contain motion.";
      alerts = mkOpt ints.unsigned 30 "Days to keep alert clips.";
      detections = mkOpt ints.unsigned 14 "Days to keep detection clips.";
    };

    settings = mkOpt attrs {} "Extra Frigate settings, merged over the generated ones (services.frigate.settings). No credentials: they end up in the Nix store.";

    mqtt = {
      enable = mkBoolOpt false "Publish events, object counts and camera state to an MQTT broker (Frigate's mqtt settings). Off: MQTT is disabled.";
      host = mkOption {
        type = str;
        example = "mqtt.lan.example.com";
        description = "MQTT broker address. With TLS it must match the broker certificate's name.";
      };
      port = mkOpt port 8883 "MQTT broker port.";
      user = mkOpt str "frigate" "MQTT user name (not secret).";
      vault-path = mkOpt str cfg.vault-path "Logical Vault KV path holding the MQTT password. A secret of its own lets the broker host read it without the camera passwords.";
      passwordField = mkOpt str "mqtt_password" "Field of the Vault KV secret (mqtt.vault-path) holding the MQTT password.";
      caVaultPath = mkOpt (nullOr str) null "Vault path whose `certificate` field is the CA that signed the broker's TLS certificate, for example a PKI mount's `<mount>/cert/ca`. Set: TLS with verification. Null: plain MQTT without TLS.";
    };

    vault-path = mkOpt str "secret/campground/frigate" "Logical Vault KV path holding the camera passwords (one field per camera, see cameras.<name>.passwordField).";
    kvVersion = mkOpt (enum ["v1" "v2"]) "v2" "Vault KV version.";
    role-id = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.role-id or "/var/lib/vault/frigate/role-id") "Absolute path to the Vault AppRole role-id file.";
    secret-id = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.secret-id or "/var/lib/vault/frigate/secret-id") "Absolute path to the Vault AppRole secret-id file.";
    vault-address = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.address or "https://vault.lan.aicampground.com") "Vault server address.";
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = hasPrefix "/" cfg.storageDir;
        message = "fmf.services.media.frigate.storageDir must be an absolute path.";
      }
      {
        assertion = cfg.cameras != {};
        message = "fmf.services.media.frigate.cameras must list at least one camera.";
      }
    ];

    services.frigate = {
      enable = true;
      inherit (cfg) package hostname;
      settings = recursiveUpdate {
        mqtt =
          if cfg.mqtt.enable
          then mqttSettings // optionalAttrs (cfg.mqtt.caVaultPath != null) {tls_ca_certs = mqttCaFile;}
          else {enabled = false;};
        cameras = mapAttrs cameraSettings cfg.cameras;
        record = {
          enabled = true;
          continuous.days = cfg.retain.continuous;
          motion.days = cfg.retain.motion;
          alerts.retain.days = cfg.retain.alerts;
          detections.retain.days = cfg.retain.detections;
        };
      }
      cfg.settings;
      # The build-time config check has no secrets; give each placeholder a dummy value.
      preCheckConfig =
        concatStrings (mapAttrsToList (name: _: ''
            export ${passwordVar name}=check
          '')
          cfg.cameras)
        + optionalString cfg.mqtt.enable ''
          export FRIGATE_MQTT_PASSWORD=check
        '';
    };

    # The UI on its own port (Frigate's login applies); the upstream module keeps its internal,
    # unauthenticated 127.0.0.1:5000 listener in the vhost's extraConfig.
    services.nginx.virtualHosts.${cfg.hostname}.listen = [
      {
        addr = "0.0.0.0";
        inherit (cfg) port;
      }
    ];
    networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall [cfg.port];

    # Storage outside /var/lib/frigate: bind it in. nofail, so a missing dataset only keeps Frigate
    # down (it requires the mount) and never blocks boot or nginx's other sites.
    fileSystems.${stateDir} = mkIf bindStorage {
      device = cfg.storageDir;
      fsType = "none";
      options = [
        "bind"
        "nofail"
        "x-systemd.requires=frigate-storage.service"
        "x-systemd.after=frigate-storage.service"
      ];
    };

    # The bind source must exist before the mount, which runs before tmpfiles. Ownership is fixed by
    # Frigate's StateDirectory when it starts.
    systemd.services.frigate-storage = mkIf bindStorage {
      description = "Create Frigate's storage directory";
      unitConfig = {
        DefaultDependencies = false;
        RequiresMountsFor = [cfg.storageDir];
      };
      before = ["var-lib-frigate.mount"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.coreutils}/bin/mkdir -p -m 0750 ${escapeShellArg cfg.storageDir}";
      };
    };

    systemd.services.frigate.unitConfig.RequiresMountsFor = [stateDir];

    fmf.services.identity.vault-agent = {
      enable = true;
      services.frigate = {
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
        # urlquery: the password goes into the userinfo of an RTSP URL.
        secrets.environment.templates.frigate-cameras.text = ''
          {{ with secret "${cfg.vault-path}" }}
          ${concatStrings (mapAttrsToList (name: cam: ''
              ${passwordVar name}={{ ${dataField cam.passwordField} | urlquery }}
            '')
            cfg.cameras)}{{ end }}
        '';
        # A separate template, so the MQTT password can live in its own secret. Use a password
        # without quotes or backslashes (for example hex): systemd reads this file as an EnvironmentFile.
        secrets.environment.templates.frigate-mqtt = mkIf cfg.mqtt.enable {
          text = ''
            {{ with secret "${cfg.mqtt.vault-path}" }}
            FRIGATE_MQTT_PASSWORD={{ ${dataField cfg.mqtt.passwordField} }}
            {{ end }}
          '';
        };
        secrets.file.files."mqtt-ca.pem" = mkIf (cfg.mqtt.enable && cfg.mqtt.caVaultPath != null) {
          text = ''
            {{ with secret "${cfg.mqtt.caVaultPath}" }}{{ .Data.certificate }}{{ end }}
          '';
        };
      };
    };
  };
}
