{
  options,
  config,
  pkgs,
  lib,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.identity.user-secrets;

  root = "/var/lib/vault/users";
  # What should exist under ${root}: nothing when the module is off.
  wanted = if cfg.enable then cfg.users else {};
  # A `case` pattern matching exactly these names ('' matches nothing real).
  casePattern = names:
    if names == [] then "''" else concatMapStringsSep "|" escapeShellArg names;
in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.identity.user-secrets = with types; {
    enable = mkEnableOption "user-secrets";
    role-id =
      mkOpt str config.fmf.services.identity.vault-agent.settings.vault.role-id
      "Absolute path to the Vault role-id";
    secret-id =
      mkOpt str config.fmf.services.identity.vault-agent.settings.vault.secret-id
      "Absolute path to the Vault secret-id";
    vault-path =
      mkOpt str "secret/campground/users"
      "The Vault path to the KV containing the User Secrets.";
    kvVersion = mkOption {
      type = enum ["v1" "v2"];
      default = "v2";
      description = "KV store version";
    };
    vault-address = mkOption {
      type = str;
      default = config.fmf.services.identity.vault-agent.settings.vault.address;
      description = "The address of your Vault";
    };

    users = mkOption {
      type = attrsOf (attrsOf (listOf str));
      default = {};
      description = "The list of users and their secrets.";
    };
  };

  config = mkMerge [
  {
    # Clean up after removed secrets. Runs on every switch and boot, outside `mkIf cfg.enable`
    # so it also clears everything once the module is turned off. Removes a user's directory
    # when the user is no longer configured, and any file that is no longer in a user's
    # `files` list (the copy service also does this, but only when it runs again).
    # Symlinks are skipped, so nothing outside ${root} can be deleted through one.
    system.activationScripts.user-secrets-prune.text = ''
      if [ -d ${root} ] && [ ! -L ${root} ]; then
        for dir in ${root}/*; do
          [ -d "$dir" ] && [ ! -L "$dir" ] || continue
          user=''${dir##*/}
          case "$user" in
            ${casePattern (attrNames wanted)}) ;;
            *)
              echo "user-secrets: removing $dir (user no longer configured)"
              rm -rf -- "$dir"
              continue
              ;;
          esac
          for file in "$dir"/*; do
            [ -e "$file" ] || [ -L "$file" ] || continue
            name=''${file##*/}
            case "$user/$name" in
              ${casePattern (concatLists (mapAttrsToList (user: s: map (f: "${user}/${f}") s.files) wanted))}) ;;
              *)
                echo "user-secrets: removing $file (secret no longer configured)"
                rm -rf -- "$file"
                ;;
            esac
          done
        done
      fi
    '';
  }
  (mkIf cfg.enable {
    fmf.services.identity.vault-agent.services =
      lib.mapAttrs' (user: secrets: {
        name = "user-secrets-${user}";
        value = {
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
          secrets.file.files = lib.listToAttrs (map (secret: {
              name = "${user}-${secret}";
              value = {
                text = ''
                  {{ with secret "${cfg.vault-path}/${user}" }}{{ if eq "${cfg.kvVersion}" "v1" }}{{ .Data.${secret} }}{{ else }}{{ .Data.data.${secret} }}{{ end }}{{ end }}
                '';
                permissions = "0400";
                change-action = "restart";
              };
            })
            secrets.files);
        };
      })
      cfg.users;

    # Create systemd services for each user to handle secret copying
    systemd.services =
      lib.mapAttrs' (user: secrets: {
        name = "user-secrets-${user}";
        value = {
          description = "Copy Secret Service for ${user}";
          wantedBy = ["multi-user.target"];
          after = ["sssd.service"];
          serviceConfig = {
            ExecStart = "${pkgs.bash}/bin/bash -c 'rm -rf /var/lib/vault/users/${user} && mkdir -p /var/lib/vault/users/${user} && chown ${user} /var/lib/vault/users/${user} && chmod 0700 /var/lib/vault/users/${user} && echo Move files && for secret in ${
              lib.concatStringsSep " " secrets.files
            }; do cp /tmp/detsys-vault/${user}-$secret /var/lib/vault/users/${user}/$secret && chown ${user} /var/lib/vault/users/${user}/$secret && chmod 0400 /var/lib/vault/users/${user}/$secret; done'";
            Type = "oneshot";
            # Home Manager's sshKeys activation copies these files into ~/.ssh. It ran during the switch,
            # before this refresh finished, so run it again now that the files are fresh. "-": a host
            # without home-manager for this user has no such unit, and that is not a failure.
            ExecStartPost = "-${pkgs.systemd}/bin/systemctl restart --no-block home-manager-${user}.service";
          };
        };
      })
      cfg.users;

    # Re-fetch every user's secrets on each `nixos-rebuild switch`, not only when the units change:
    # restart each user's vault-agent sidecar (matched by glob, whatever its exact unit name) and the copy
    # service, in one transaction so the copy runs after the agent. --no-block: activation does not wait
    # on Vault. `|| true`: at boot systemd is not running yet and the units start normally anyway.
    system.activationScripts.user-secrets-refresh = ''
      ${pkgs.systemd}/bin/systemctl restart --no-block ${
        lib.concatMapStringsSep " " (user: "'*vaultAgent*user-secrets-${user}*' user-secrets-${user}.service")
        (lib.attrNames cfg.users)
      } 2>/dev/null || true
    '';
  })
  ];
}
