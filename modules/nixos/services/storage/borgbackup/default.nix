{ lib, config, pkgs, ... }:
with lib;
with lib.fmf;
let
  cfg = config.fmf.services.storage.borgbackup;
  prometheusCfg = config.fmf.services.observability.prometheus;
  fileExporterDir = prometheusCfg.fileExporterDir;

  # ---- Alerts (cfg.alerts) ----------------------------------------------------------------------
  host = config.networking.hostName;
  # <job>.last-success: mtime = end of the last successful run (borgbackup-succeeded@).
  # <job>.missed-alerted: mtime = when the missed check last posted for that job.
  alertStateDir = "/var/lib/borgbackup-alerts";
  # Local copy of the webhook URL, like the passphrase: alerts do not need Vault at run time.
  webhookFile = name: "/var/lib/vault/${name}-webhook-url";

  # Posts one message for one job. Exits non-zero when it cannot post, so the calling unit
  # fails and shows in `systemctl --failed`; the message is in that unit's journal.
  postAlert = pkgs.writeShellApplication {
    name = "borgbackup-alert-post";
    runtimeInputs = [ pkgs.coreutils pkgs.curl pkgs.jq ];
    text = ''
      job="$1"
      message="$2"
      url_file="${webhookFile "$job"}"
      if [ ! -s "$url_file" ]; then
        echo "cannot post the alert for $job: $url_file is missing or empty (set key webhook_url in Vault ${cfg.vault-path})" >&2
        echo "alert text: $message" >&2
        exit 1
      fi
      # The URL is a credential: pass it in a curl config on a pipe, not on the command line.
      if ! jq -nc --arg text "$message" '{text: $text}' \
        | curl --fail --silent --show-error --max-time 30 --retry 3 \
            --config <(printf 'url = "%s"\n' "$(cat "$url_file")") \
            --header 'Content-Type: application/json' --data @- --output /dev/null; then
        echo "posting the alert for $job to the webhook failed" >&2
        echo "alert text: $message" >&2
        exit 1
      fi
      echo "posted: $message"
    '';
  };

in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.storage.borgbackup = with types; {
    enable = mkBoolOpt false "Whether or not to enable Borg Backups.";
    jobs = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule
        ({ config, ... }: # Access the config which contains `_module.args`
          {
            options = {
              paths = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                description = "List of paths to backup.";
              };
              encryption = {
                mode = lib.mkOption {
                  type = lib.types.str;
                  default = "repokey-blake2";
                  description = "Encryption mode.";
                };
                passCommand = lib.mkOption {
                  type = lib.types.str;
                  default = "cat /var/lib/vault/borg-passphrase";
                  description = "encryptiong key";
                };
              };
              sshKeyFromVault = mkBoolOpt false ''
                Render this job's SSH private key from the field `<name>_ssh_key` of the secret at
                `vault-path` and copy it to `/var/lib/vault/<name>-ssh-key` (mode 0600). Point
                `environment.BORG_RSH` at that file. The job already reads that secret, so its Vault
                policy does not change. See README.md next to this module.
              '';
              environment = {
                BORG_RSH = lib.mkOption {
                  type = lib.types.str;
                  default =
                    "ssh -o 'StrictHostKeyChecking=no' -i /home/mcamp/.ssh/id_ed25519";
                  description = "SSH command for Borg to use.";
                };
              };
              repo = lib.mkOption {
                type = lib.types.str;
                description = "Repository location.";
              };
              compression = lib.mkOption {
                type = lib.types.str;
                default = "auto,zstd";
                description = "Compression method and options.";
              };
              startAt = lib.mkOption {
                type = lib.types.str;
                description = "Schedule for the backup job.";
              };
              preHook = lib.mkOption {
                type = lib.types.lines;
                description = ''
                  Shell commands to run before the backup.
                  This can for example be used to mount file systems.
                '';
                default = "";
                example = ''
                  # To add excluded paths at runtime
                  extraCreateArgs="$extraCreateArgs --exclude /some/path"
                '';
              };
              postHook = lib.mkOption {
                #TODO: Think about adding hte default prom script outside of the options so it always happens
                type = lib.types.lines;
                description = ''
                  Shell commands to run just before exit. They are executed
                  even if a previous command exits with a non-zero exit code.
                  The latter is available as `$exitStatus`.
                '';
                default = ''
                  mkdir -p ${fileExporterDir}
                  jobName="${config._module.args.name}"
                  if [ $exitStatus -eq 0 ]; then
                    echo "borg_backup_success{job=\"$jobName\"} 1" > ${fileExporterDir}/borg-backup-$jobName.prom
                  else
                    echo "borg_backup_success{job=\"$jobName\"} 0" > ${fileExporterDir}/borg-backup-$jobName.prom
                  fi
                  echo "borg_backup_last_run{job=\"$jobName\"} $(date +%s)" >> ${fileExporterDir}/borg-backup-$jobName.prom
                '';
              };
              readWritePaths = lib.mkOption {
                type = with lib.types; listOf path;
                description = ''
                  By default, borg cannot write anywhere on the system but
                  `$HOME/.config/borg` and `$HOME/.cache/borg`.
                  If, for example, your preHook script needs to dump files
                  somewhere, put those directories here.
                '';
                default = [ fileExporterDir ];
                example = [ "/var/backup/mysqldump" ];
              };
              extraArgs = mkOption {
                type = with types; coercedTo (listOf str) escapeShellArgs str;
                description = lib.mdDoc ''
                  Additional arguments for all {command}`borg` calls the
                  service has. Handle with care.
                '';
                default = [ ];
                example = [ "--remote-path=/path/to/borg" ];
              };
              extraCreateArgs = mkOption {
                type = with types; coercedTo (listOf str) escapeShellArgs str;
                description = lib.mdDoc ''
                  Additional arguments for {command}`borg create`.
                  Use this for --exclude patterns.
                '';
                default = [ ];
                example = [ "--exclude=/path/to/exclude" ];
              };
              exclude = mkOption {
                type = with types; listOf str;
                description = "Paths/patterns to exclude from backup.";
                default = [ ];
                example = [ "/var/log" "*.tmp" ];
              };
              prune.keep = mkOption {
                # Same type as services.borgbackup.jobs.<name>.prune.keep; passed straight through.
                type = with types;
                  attrsOf (either int (strMatching "[[:digit:]]+[Hdwmy]"));
                description = ''
                  Retention for `borg prune` (followed by `borg compact`) after each backup.
                  Only this job's archives are considered. Empty means never prune.
                '';
                default = { };
                example = {
                  daily = 7;
                  weekly = 4;
                  monthly = 6;
                };
              };
            };
          }));
      default = { };
      description = "Borg backup jobs configuration.";
    };

    role-id = mkOpt str config.fmf.services.identity.vault-agent.settings.vault.role-id
      "Absolute path to the Vault role-id";
    secret-id =
      mkOpt str config.fmf.services.identity.vault-agent.settings.vault.secret-id
      "Absolute path to the Vault secret-id";
    vault-path = mkOpt str "secret/campground/borg"
      "The Vault path to the KV containing the KVs that are for each database";
    kvVersion = mkOption {
      type = enum [ "v1" "v2" ];
      default = "v2";
      description = "KV store version";
    };
    vault-address = mkOption {
      type = str;
      default = config.fmf.services.identity.vault-agent.settings.vault.address;
      description = "The address of your Vault";
    };

    alerts = {
      enable = mkBoolOpt false ''
        Post to a Mattermost (or Slack-compatible) incoming webhook when a job fails, and when a
        job has had no successful run for `alerts.missedAfterHours`. The webhook URL is the key
        `webhook_url` of the secret at `vault-path`. See README.md next to this module.
      '';
      missedAfterHours = mkOpt ints.positive 26
        "Hours without a successful run after which a job counts as missed. Set it above the job interval (26 suits daily jobs).";
    };
  };

  config = lib.mkIf cfg.enable (mkMerge [ {
    # Each job's readWritePaths includes fileExporterDir (the metrics postHook writes there), and
    # systemd does not start a unit whose ReadWritePaths entry is missing (226/NAMESPACE). The
    # prometheus module creates the directory only when the exporter is on, so create it otherwise.
    systemd.tmpfiles.rules =
      optional (!(prometheusCfg.enable || prometheusCfg.exporter-enable))
        "d ${fileExporterDir} 0755 root root -";

    # sshKeyFromVault is this module's own option; the NixOS job does not know it.
    services.borgbackup.jobs =
      lib.mapAttrs (name: jobConfig: removeAttrs jobConfig [ "sshKeyFromVault" ]) cfg.jobs;
    systemd.services = lib.genAttrs (lib.attrNames cfg.jobs) (name: {
      description = "Copy the Vault secrets for ${name} Borg Backup job";
      serviceConfig.Type = "oneshot";
      serviceConfig.User = "root";
      script = ''
        mkdir -p /var/lib/vault
        cp /tmp/detsys-vault/${name}-borg-passphrase /var/lib/vault/${name}-borg-passphrase
      '' + optionalString cfg.alerts.enable ''
        cp /tmp/detsys-vault/${name}-webhook-url ${webhookFile name}
      '' + optionalString cfg.jobs.${name}.sshKeyFromVault ''
        key=/tmp/detsys-vault/${name}-ssh-key
        # The template renders an empty file when the Vault field is missing.
        if ! grep -q 'PRIVATE KEY' "$key"; then
          echo "$key holds no private key: set the field ${name}_ssh_key of the Vault secret ${cfg.vault-path}" >&2
          exit 1
        fi
        install -m 0600 "$key" /var/lib/vault/${name}-ssh-key
      '';
      wantedBy = [ "multi-user.target" ];
    });
    fmf.services.identity.vault-agent.services = lib.genAttrs (lib.attrNames cfg.jobs)
      (name: {
        settings = {
          vault.address = cfg.vault-address;
          auto_auth = {
            method = [{
              type = "approle";
              config = {
                role_id_file_path = cfg.role-id;
                secret_id_file_path = cfg.secret-id;
                remove_secret_id_file_after_reading = false;
              };
            }];
          };
        };

        secrets = {
          file = {
            files = {
              "${name}-borg-passphrase" = {
                text = ''
                  {{ with secret "${cfg.vault-path}" }}{{ if eq "${cfg.kvVersion}" "v1" }}{{ .Data.${name} }}{{ else }}{{ .Data.data.${name} }}{{ end }}{{ end }}
                '';
                permissions = "0600";
                change-action = "restart";
              };
            } // optionalAttrs cfg.alerts.enable {
              # Same secret as the passphrase, so the job's Vault policy does not change.
              # Renders empty when the key is missing; borgbackup-alert-post then says so.
              "${name}-webhook-url" = {
                text = ''
                  {{ with secret "${cfg.vault-path}" }}{{ if eq "${cfg.kvVersion}" "v1" }}{{ with .Data.webhook_url }}{{ . }}{{ end }}{{ else }}{{ with .Data.data.webhook_url }}{{ . }}{{ end }}{{ end }}{{ end }}
                '';
                permissions = "0600";
                change-action = "restart";
              };
            } // optionalAttrs cfg.jobs.${name}.sshKeyFromVault {
              # Same secret again, so the job's Vault policy does not change.
              "${name}-ssh-key" = {
                text = ''
                  {{ with secret "${cfg.vault-path}" }}{{ if eq "${cfg.kvVersion}" "v1" }}{{ with .Data.${name}_ssh_key }}{{ . }}{{ end }}{{ else }}{{ with .Data.data.${name}_ssh_key }}{{ . }}{{ end }}{{ end }}{{ end }}
                '';
                permissions = "0600";
                change-action = "restart";
              };
            };
          };
        };
      });
  }

  (mkIf cfg.alerts.enable {
    # Each job: a failure posts an alert, a success records the time for the missed check.
    systemd.services = mapAttrs' (name: _: nameValuePair "borgbackup-job-${name}" {
      onFailure = [ "borgbackup-failed@${name}.service" ];
      onSuccess = [ "borgbackup-succeeded@${name}.service" ];
    }) cfg.jobs // {
      "borgbackup-failed@" = {
        description = "Post the failure of Borg Backup job %i to the alerts webhook";
        serviceConfig.Type = "oneshot";
        path = [ config.systemd.package ];
        scriptArgs = "%i";
        script = ''
          job="$1"
          unit="borgbackup-job-$job.service"
          # Only the lines of the failed run.
          id=$(systemctl show --property InvocationID --value "$unit")
          log=$(journalctl "_SYSTEMD_INVOCATION_ID=$id" --lines 15 --output cat --no-pager 2>&1) \
            || log="(could not read the journal: $log)"
          ${postAlert}/bin/borgbackup-alert-post "$job" "$(printf '%s\n%s\n```\n%s\n```' \
            ":x: Borg backup FAILED on ${host}: job $job" \
            "Full log on ${host}: journalctl -u $unit" \
            "$log")"
        '';
      };

      "borgbackup-succeeded@" = {
        description = "Record the last success of Borg Backup job %i";
        serviceConfig.Type = "oneshot";
        scriptArgs = "%i";
        script = ''touch ${alertStateDir}/"$1".last-success'';
      };

      # Catches every way a job can stop succeeding without failing: the timer did not fire
      # (host off at the scheduled time, timer missing), or the job hangs.
      borgbackup-missed-check = {
        description = "Alert on Borg Backup jobs without a success in ${toString cfg.alerts.missedAfterHours} hours";
        serviceConfig.Type = "oneshot";
        path = [ pkgs.coreutils ];
        script = ''
          hours=${toString cfg.alerts.missedAfterHours}
          now=$(date +%s)
          status=0
          for job in ${escapeShellArgs (attrNames cfg.jobs)}; do
            stamp=${alertStateDir}/$job.last-success
            alerted=${alertStateDir}/$job.missed-alerted
            if [ ! -e "$stamp" ]; then
              # New job, or the state directory was lost. Start the window now instead of
              # alerting at once; a job that never succeeds is reported after $hours hours.
              echo "$job: no success recorded; starting the $hours-hour window now"
              touch "$stamp"
              continue
            fi
            last=$(stat --format %Y "$stamp")
            age=$(( (now - last) / 3600 ))
            if [ "$age" -lt "$hours" ]; then
              continue
            fi
            if [ "$alerted" -nt "$stamp" ]; then
              echo "$job: last success $age hours ago; alert already posted"
              continue
            fi
            echo "$job: last success $age hours ago; posting an alert"
            if ${postAlert}/bin/borgbackup-alert-post "$job" "$(printf '%s\n%s' \
                ":warning: Borg backup MISSED on ${host}: job $job has not succeeded for $age hours (last success $(date --date "@$last" '+%F %R %Z'))." \
                "Check on ${host}: systemctl status borgbackup-job-$job; systemctl list-timers borgbackup-job-$job")"; then
              touch "$alerted"
            else
              status=1
            fi
          done
          exit "$status"
        '';
      };
    };

    systemd.timers.borgbackup-missed-check = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "hourly";
        Persistent = true;
      };
    };

    systemd.tmpfiles.rules = [ "d ${alertStateDir} 0700 root root -" ];
  })
  ]);
}
