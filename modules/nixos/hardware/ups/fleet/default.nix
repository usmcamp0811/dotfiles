{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.hardware.ups.fleet;
  host = config.networking.hostName;
  nut = config.power.ups.package;

  # ---- This host's place in the map -------------------------------------------------------------
  # UPSes whose USB/serial cable is plugged into this host: it runs their driver and upsd.
  monitored = filterAttrs (_: ups: ups.monitoredBy == host) cfg.upses;
  isServer = monitored != {};
  # The UPS whose outlets power this host: listed in `hosts`, or implied when the host monitors
  # exactly one UPS and is not listed.
  poweredBy =
    if cfg.hosts ? ${host}
    then cfg.hosts.${host}.ups
    else if length (attrNames monitored) == 1
    then head (attrNames monitored)
    else null;
  active = isServer || poweredBy != null;
  hostCfg = cfg.hosts.${host} or {};
  grace =
    if (hostCfg.onBatteryGrace or null) != null
    then hostCfg.onBatteryGrace
    else cfg.policy.onBatteryGrace;
  # null also when the name is unknown; an assertion reports that.
  myUps =
    if poweredBy != null
    then cfg.upses.${poweredBy} or null
    else null;
  # Only the UPS that powers the monitoring host itself is ever told to cut its outlets.
  killPower = isServer && myUps != null && monitored ? ${poweredBy} && effectiveKillPower poweredBy;
  effectiveKillPower = name:
    if cfg.upses.${name}.killPower != null
    then cfg.upses.${name}.killPower
    else cfg.policy.killPower;

  # The name upsmon and upssched know a UPS by. A server reaches its own UPSes on loopback.
  systemOf = name: ups:
    if ups.monitoredBy == host
    then "${name}@127.0.0.1${optionalString (ups.upsdPort != 3493) ":${toString ups.upsdPort}"}"
    else "${name}@${ups.address}${optionalString (ups.upsdPort != 3493) ":${toString ups.upsdPort}"}";

  # ---- Secrets ----------------------------------------------------------------------------------
  stateDir = cfg.stateDir;
  secretDir = "${stateDir}/secrets";
  useVault = cfg.secrets.source == "vault";
  primaryPasswordFile =
    if useVault
    then "${secretDir}/primary-password"
    else cfg.secrets.primaryPasswordFile;
  secondaryPasswordFile =
    if useVault
    then "${secretDir}/secondary-password"
    else cfg.secrets.secondaryPasswordFile;
  webhookUrlFile =
    if useVault
    then "${secretDir}/webhook-url"
    else cfg.secrets.webhookUrlFile;
  webhookOn = cfg.notify.webhook.enable;

  vaultTemplate = path: field: ''{{ with secret "${path}" }}{{ if eq "${cfg.secrets.vault.kvVersion}" "v1" }}{{ .Data.${field} }}{{ else }}{{ .Data.data.${field} }}{{ end }}{{ end }}'';
  secretsAgent = "ups-fleet-secrets";
  # name -> { template; mode; group } of every secret this host needs.
  wantedSecrets =
    optionalAttrs isServer {
      primary-password = {
        text = vaultTemplate "${cfg.secrets.vault.pathPrefix}/primary" "password";
        mode = "0600";
        group = "root";
      };
    }
    // {
      # Servers need it too: it is the password of the upsd user their secondaries log in as.
      secondary-password = {
        text = vaultTemplate "${cfg.secrets.vault.pathPrefix}/secondary" "password";
        mode = "0600";
        group = "root";
      };
    }
    // optionalAttrs webhookOn {
      webhook-url = {
        text = vaultTemplate "${cfg.secrets.vault.pathPrefix}/notify" "webhook_url";
        # upssched's command script runs as the upsmon user and posts UPS events.
        mode = "0640";
        group = config.power.ups.upsmon.group;
      };
    };

  # ---- Notification -----------------------------------------------------------------------------
  post = pkgs.writeShellApplication {
    name = "ups-fleet-post";
    runtimeInputs = [pkgs.coreutils pkgs.curl pkgs.jq pkgs.util-linux];
    text = ''
      # Best effort: the network, or the chat server, may already be gone during an outage.
      message="[power] ${host}: $*"
      logger -t ups-fleet -- "$message" || true
      ${optionalString webhookOn ''
        url_file=${escapeShellArg webhookUrlFile}
        if [ -r "$url_file" ] && [ -s "$url_file" ]; then
          jq -nc --arg text "$message" --arg username ${escapeShellArg cfg.notify.webhook.username} \
              '{text: $text, username: $username}' \
            | curl -fsS --max-time 10 -H 'Content-Type: application/json' --data @- "$(cat "$url_file")" >/dev/null \
            || logger -t ups-fleet "webhook post failed" || true
        else
          logger -t ups-fleet "webhook URL file $url_file missing; not posted" || true
        fi
      ''}
      ${optionalString (cfg.notify.extraCommand != "") ''
        (
          export UPS_FLEET_HOST=${escapeShellArg host} UPS_FLEET_MESSAGE="$message"
          ${cfg.notify.extraCommand}
        ) || logger -t ups-fleet "notify.extraCommand failed" || true
      ''}
      exit 0
    '';
  };

  runDir = "/run/ups-fleet";
  fsdRequest = "${runDir}/fsd-request";

  # upssched's CMDSCRIPT, run as the upsmon user. It only posts and drops a request file: the
  # shutdown itself is started by a root unit watching that file.
  schedCmd = pkgs.writeShellScript "ups-fleet-sched" ''
    export PATH=${makeBinPath [pkgs.coreutils nut]}
    export NUT_CONFPATH=/etc/nut NUT_STATEPATH=/var/lib/nut
    case "$1" in
      shutdown-timer)
        touch ${fsdRequest}
        ;;
      event)
        detail=""
        if [ -n "''${UPSNAME:-}" ]; then
          charge=$(upsc "$UPSNAME" battery.charge 2>/dev/null || true)
          runtime=$(upsc "$UPSNAME" battery.runtime 2>/dev/null || true)
          detail=" (charge ''${charge:-?}%, runtime ''${runtime:-?}s)"
        fi
        case "''${NOTIFYTYPE:-}" in
          ONBATT) what="on battery; shutdown in ${toString grace}s unless power returns" ;;
          ONLINE) what="power restored" ;;
          LOWBATT) what="LOW BATTERY" ;;
          FSD) what="forced shutdown signalled" ;;
          COMMBAD) what="lost contact with the UPS" ;;
          COMMOK) what="contact with the UPS restored" ;;
          NOCOMM) what="UPS unreachable" ;;
          REPLBATT) what="UPS reports its battery needs replacing" ;;
          *) what="''${NOTIFYTYPE:-unknown event}" ;;
        esac
        ${post}/bin/ups-fleet-post "''${UPSNAME:-UPS}: $what$detail"
        ;;
    esac
  '';

  eventTypes = ["ONBATT" "ONLINE" "LOWBATT" "FSD" "COMMBAD" "COMMOK" "NOCOMM" "REPLBATT"];
  schedRules = pkgs.writeText "upssched.conf" (concatLines (
    [
      "CMDSCRIPT ${schedCmd}"
      "PIPEFN ${runDir}/upssched.pipe"
      "LOCKFN ${runDir}/upssched.lock"
    ]
    # The shutdown timer runs only for the UPS that powers this host.
    ++ optionals (myUps != null) [
      "AT ONBATT ${systemOf poweredBy myUps} START-TIMER shutdown-timer ${toString grace}"
      "AT ONLINE ${systemOf poweredBy myUps} CANCEL-TIMER shutdown-timer"
    ]
    # UPS events are posted once, by the host that monitors the UPS, not by every host on it.
    ++ concatLists (mapAttrsToList (name: ups:
      map (ev: "AT ${ev} ${systemOf name ups} EXECUTE event") eventTypes)
    monitored)
  ));

  # upsmon's SHUTDOWNCMD (run as root). Leaves a marker so the next boot can report it.
  shutdownCmd = pkgs.writeShellScript "ups-fleet-shutdown" ''
    export PATH=${makeBinPath [pkgs.coreutils]}
    mkdir -p ${stateDir}
    date -Is > ${stateDir}/power-shutdown
    ${post}/bin/ups-fleet-post "shutting down (UPS ${toString poweredBy})"
    ${optionalString (isServer && cfg.policy.primaryWait > 0) ''
      # Monitoring host: give the hosts on its UPSes time to finish their own shutdown first.
      sleep ${toString cfg.policy.primaryWait}
    ''}
    exec ${config.systemd.package}/bin/systemctl poweroff
  '';
in {
  options.fmf.hardware.ups.fleet = with types; {
    upses = mkOpt (attrsOf (submodule ({name, ...}: {
      options = {
        monitoredBy = mkOption {
          type = str;
          description = "Host name of the machine the UPS's USB (or serial) cable is plugged into. It runs the driver and upsd, and is the upsmon primary.";
        };
        address = mkOption {
          type = str;
          description = "Address of that host that the other hosts reach upsd on. Use an IP: DNS may be gone during an outage. upsd listens on it.";
        };
        upsdPort = mkOpt port 3493 "TCP port upsd listens on.";
        description = mkOpt str name "Free-text description (model, location).";
        driver = mkOpt str "usbhid-ups" "NUT driver.";
        device = mkOpt str "auto" "NUT `port` (device). `auto` for USB HID.";
        vendorId = mkOpt (nullOr (strMatching "[0-9a-fA-F]{4}")) null "USB vendor ID, to pick the device when a host has several.";
        productId = mkOpt (nullOr (strMatching "[0-9a-fA-F]{4}")) null "USB product ID.";
        serial = mkOpt (nullOr str) null "USB serial, for two UPSes with the same IDs on one host.";
        directives = mkOpt (listOf str) [] "Extra ups.conf lines for this UPS (e.g. `pollonly`, `offdelay = 60`).";
        killPower = mkOpt (nullOr bool) null "Override policy.killPower for this UPS.";
      };
    }))) {} "Every UPS in the fleet, by NUT name.";

    hosts = mkOpt (attrsOf (submodule {
      options = {
        ups = mkOption {
          type = str;
          description = "Name (in `upses`) of the UPS whose outlets power this host.";
        };
        onBatteryGrace = mkOpt (nullOr ints.positive) null "Override policy.onBatteryGrace for this host.";
      };
    })) {} "Which UPS powers which host. A host that monitors exactly one UPS and is not listed is assumed to be powered by it.";

    policy = {
      onBatteryGrace = mkOpt ints.positive 120 ''
        Seconds on battery after which a host shuts down. On the host that monitors the UPS this
        also sets the forced-shutdown flag, so every host on that UPS goes down. Cancelled if
        power returns first.
      '';
      minRuntime = mkOpt (nullOr ints.positive) null ''
        Seconds of estimated runtime below which the UPS counts as low battery (driver flags
        `ignorelb` and `override.battery.runtime.low`). Every host on the UPS then shuts down at
        once, whatever the grace timer says. null keeps the UPS's own low-battery signal.
      '';
      minCharge = mkOpt (nullOr (ints.between 1 99)) null "Like minRuntime, for battery charge in percent.";
      killPower = mkBoolOpt false ''
        After the hosts are down, tell the UPS to switch its outlets off. It switches them back
        on when mains power returns, so hosts set to power on after AC loss boot by themselves.
        Applies only to the UPS that powers the monitoring host.
      '';
      primaryWait = mkOpt ints.unsigned 120 ''
        Seconds the monitoring host waits, once it decides to shut down, before it powers off
        (and cuts the UPS outlets). This is the time the other hosts have to shut down cleanly.
      '';
    };

    stateDir = mkOpt str "/var/lib/ups-fleet" "Holds the local copy of the secrets and the power-shutdown marker. Persist it on impermanent hosts.";

    secrets = {
      source = mkOpt (enum ["vault" "files"]) "vault" ''
        `vault`: a vault-agent oneshot copies the secrets into stateDir, so NUT never waits for
        Vault at boot. `files`: you provide the files below yourself.
      '';
      primaryPasswordFile = mkOpt (nullOr str) null "files: password of the upsd user the monitoring host's upsmon logs in as.";
      secondaryPasswordFile = mkOpt (nullOr str) null "files: password of the upsd user every other host's upsmon logs in as.";
      webhookUrlFile = mkOpt (nullOr str) null "files: incoming-webhook URL for notify.webhook.";
      vault = {
        pathPrefix = mkOpt str "secret/campground/ups" "KV path prefix. Reads <prefix>/primary (password), <prefix>/secondary (password), <prefix>/notify (webhook_url).";
        kvVersion = mkOpt (enum ["v1" "v2"]) "v2" "KV engine version.";
        address = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.address or "") "Vault address.";
        role-id = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.role-id or "") "Path to the AppRole role-id.";
        secret-id = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.secret-id or "") "Path to the AppRole secret-id.";
      };
    };

    notify = {
      webhook = {
        enable = mkBoolOpt false "Post power events to a Mattermost/Slack-style incoming webhook.";
        username = mkOpt str "power" "Display name for the posts (Mattermost honours it only if username overrides are allowed).";
      };
      extraCommand = mkOpt lines "" "Shell run for every notification (as root or the upsmon user) with UPS_FLEET_HOST and UPS_FLEET_MESSAGE set. Use it for email.";
    };
  };

  config = mkIf active (mkMerge [
    {
      assertions =
        [
          {
            assertion = poweredBy == null || cfg.upses ? ${poweredBy};
            message = "fmf.hardware.ups.fleet.hosts.${host}.ups = \"${toString poweredBy}\" is not in fmf.hardware.ups.fleet.upses.";
          }
          {
            assertion = !config.fmf.hardware.ups.cp1500.enable;
            message = "${host}: fmf.hardware.ups.cp1500 and fmf.hardware.ups.fleet both configure NUT; disable cp1500 on hosts in the UPS fleet map.";
          }
          {
            assertion = useVault || (secondaryPasswordFile != null && (!isServer || primaryPasswordFile != null) && (!webhookOn || webhookUrlFile != null));
            message = "fmf.hardware.ups.fleet.secrets.source = \"files\" needs secondaryPasswordFile, primaryPasswordFile (monitoring hosts) and webhookUrlFile (with notify.webhook).";
          }
          {
            assertion = !useVault || config.fmf.services.identity.vault-agent.enable;
            message = "${host}: fmf.hardware.ups.fleet.secrets.source = \"vault\" needs fmf.services.identity.vault-agent.enable.";
          }
        ]
        ++ mapAttrsToList (name: h: {
          assertion = cfg.upses ? ${h.ups};
          message = "fmf.hardware.ups.fleet.hosts.${name}.ups refers to unknown UPS \"${h.ups}\".";
        })
        cfg.hosts;

      power.ups = {
        enable = true;
        mode =
          if isServer
          then "netserver"
          else "netclient";
        openFirewall = isServer;
        upsd.listen = optionals isServer ([{address = "127.0.0.1";}]
          ++ unique (mapAttrsToList (_: ups: {
              inherit (ups) address;
              port = ups.upsdPort;
            })
            monitored));

        ups =
          mapAttrs (name: ups: {
            inherit (ups) driver description;
            port = ups.device;
            # Cut the outlets only of the UPS that powers this host, and only with killPower.
            shutdownOrder =
              if name == poweredBy && killPower
              then 0
              else -1;
            directives =
              optional (ups.vendorId != null) "vendorid = ${ups.vendorId}"
              ++ optional (ups.productId != null) "productid = ${ups.productId}"
              ++ optional (ups.serial != null) "serial = ${builtins.toJSON ups.serial}"
              ++ optional (cfg.policy.minRuntime != null || cfg.policy.minCharge != null) "ignorelb"
              ++ optional (cfg.policy.minRuntime != null) "override.battery.runtime.low = ${toString cfg.policy.minRuntime}"
              ++ optional (cfg.policy.minCharge != null) "override.battery.charge.low = ${toString cfg.policy.minCharge}"
              ++ ups.directives;
          })
          monitored;

        users = optionalAttrs isServer {
          fleet-primary = {
            upsmon = "primary";
            passwordFile = primaryPasswordFile;
          };
          fleet-secondary = {
            upsmon = "secondary";
            passwordFile = secondaryPasswordFile;
          };
        };

        upsmon = {
          monitor =
            mapAttrs (name: ups: {
              system = systemOf name ups;
              powerValue =
                if name == poweredBy
                then 1
                else 0;
              user = "fleet-primary";
              passwordFile = primaryPasswordFile;
              type = "primary";
            })
            monitored
            // optionalAttrs (myUps != null && !(monitored ? ${poweredBy})) {
              ${poweredBy} = {
                system = systemOf poweredBy myUps;
                powerValue = 1;
                user = "fleet-secondary";
                passwordFile = secondaryPasswordFile;
                type = "secondary";
              };
            };
          settings = {
            MINSUPPLIES =
              if poweredBy != null
              then 1
              else 0;
            SHUTDOWNCMD = "${shutdownCmd}";
            POWERDOWNFLAG =
              if killPower
              then "/run/killpower"
              else null;
            NOTIFYFLAG = map (ev: [ev "SYSLOG+EXEC"]) (eventTypes ++ ["SHUTDOWN"]);
          };
        };
        schedulerRules = "${schedRules}";
      };

      systemd.tmpfiles.rules = [
        "d ${runDir} 0750 ${config.power.ups.upsmon.user} ${config.power.ups.upsmon.group} -"
        "d ${stateDir} 0750 root ${config.power.ups.upsmon.group} -"
      ];

      # The passwords are read at start (LoadCredential). On a fresh host they appear once the
      # secrets oneshot has run, and upsd may start before its LISTEN address exists: keep retrying.
      systemd.services.upsmon = {
        unitConfig.StartLimitIntervalSec = 0;
        serviceConfig = {
          Restart = "on-failure";
          RestartSec = 15;
        };
      };
      systemd.services.upsd = mkIf isServer {
        wants = ["network-online.target"];
        after = ["network-online.target"];
        unitConfig.StartLimitIntervalSec = 0;
        serviceConfig = {
          Restart = "on-failure";
          RestartSec = 15;
        };
      };

      # upssched (as the upsmon user) asks for a shutdown by creating fsdRequest; root acts on it.
      # `upsmon -c fsd` on the monitoring host sets FSD on the UPS, so its secondaries go down too;
      # on any other host it shuts down only that host.
      systemd.paths.ups-fleet-fsd = {
        wantedBy = ["multi-user.target"];
        pathConfig.PathExists = fsdRequest;
      };
      systemd.services.ups-fleet-fsd = {
        description = "UPS fleet: on battery too long, start the shutdown";
        environment = {
          NUT_CONFPATH = "/etc/nut";
          NUT_STATEPATH = "/var/lib/nut";
        };
        serviceConfig.Type = "oneshot";
        script = ''
          rm -f ${fsdRequest}
          ${post}/bin/ups-fleet-post "on battery for ${toString grace}s; starting shutdown"
          exec ${nut}/sbin/upsmon -c fsd
        '';
      };

      # Report a power shutdown once the host is back.
      systemd.services.ups-fleet-boot-report = {
        description = "UPS fleet: report a return from a power shutdown";
        wantedBy = ["multi-user.target"];
        wants = ["network-online.target"];
        after = ["network-online.target"] ++ optional useVault "${secretsAgent}.service";
        unitConfig.ConditionPathExists = "${stateDir}/power-shutdown";
        serviceConfig.Type = "oneshot";
        script = ''
          when=$(cat ${stateDir}/power-shutdown)
          rm -f ${stateDir}/power-shutdown
          ${post}/bin/ups-fleet-post "back up after a power shutdown at $when"
        '';
      };
    }

    (mkIf useVault {
      # Copies the rendered secrets to stateDir. NUT reads only that copy, so a Vault outage at boot
      # never stops the shutdown machinery: it keeps the last good secrets.
      systemd.services.${secretsAgent} = {
        description = "UPS fleet: refresh NUT and notification secrets from Vault";
        wantedBy = ["multi-user.target"];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        path = [pkgs.coreutils pkgs.diffutils config.systemd.package];
        script = ''
          changed=0
          install -d -m 0750 -o root -g ${config.power.ups.upsmon.group} ${secretDir}
          ${concatStrings (mapAttrsToList (name: s: ''
              src=/tmp/detsys-vault/ups-${name}
              dst=${secretDir}/${name}
              if [ -s "$src" ]; then
                if ! cmp -s "$src" "$dst"; then
                  install -m ${s.mode} -o root -g ${s.group} "$src" "$dst.tmp"
                  mv -f "$dst.tmp" "$dst"
                  changed=1
                fi
              else
                echo "Vault rendered nothing for ${name}; keeping the existing copy" >&2
              fi
            '')
            wantedSecrets)}
          if [ "$changed" = 1 ]; then
            systemctl --no-block try-restart upsd.service upsmon.service
          fi
        '';
      };
      # Bound the wait for Vault so it cannot hold up a boot or a switch.
      systemd.services."detsys-vaultAgent-${secretsAgent}".serviceConfig.TimeoutStartSec = "60s";

      fmf.services.identity.vault-agent.services.${secretsAgent} = {
        settings = {
          vault.address = cfg.secrets.vault.address;
          auto_auth.method = [
            {
              type = "approle";
              config = {
                role_id_file_path = cfg.secrets.vault.role-id;
                secret_id_file_path = cfg.secrets.vault.secret-id;
                remove_secret_id_file_after_reading = false;
              };
            }
          ];
        };
        secrets.file = {
          change-action = "restart";
          files = mapAttrs' (name: s:
            nameValuePair "ups-${name}" {
              inherit (s) text;
              permissions = "0400";
            })
          wantedSecrets;
        };
      };
    })
  ]);
}
