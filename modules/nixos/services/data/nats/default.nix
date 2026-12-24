{
  lib,
  config,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.data.nats;
  nats = config.services.nats;

  # nats-server reads a config assembled at start (and on reload) in its runtime directory: the
  # settings from Nix, then the authorization block that vault-agent renders. The TLS files are split
  # out of one Vault PKI issuance there too. Nothing secret enters the Nix store.
  runDir = "/run/nats";

  # nixos-vault-service renders `secrets.file.files.<name>` here, inside the private /tmp the nats unit
  # shares with its vault-agent sidecar, owned by the unit's User (nats).
  vaultFile = name: "/tmp/detsys-vault/${name}";

  # The settings as NATS config: one `key: <JSON>` line per top-level key. NATS config is a superset
  # of JSON, and keeping the top level unbraced lets the authorization block be appended after it.
  staticConf = pkgs.writeText "nats-static.conf" (concatStringsSep "\n" (mapAttrsToList (k: v: "${k}: ${builtins.toJSON v}") nats.settings) + "\n");

  kvField = field:
    if cfg.kvVersion == "v2"
    then ''(index .Data.data "${field}")''
    else ''(index .Data "${field}")'';

  # One user in the authorization block. `password` is the value as NATS config text: a template
  # expression in the rendered file, a placeholder in the build-time check.
  userLine = name: user: password:
    "    { user: ${builtins.toJSON name}, password: ${password}"
    + optionalString (user.permissions != {}) ", permissions: ${builtins.toJSON user.permissions}"
    + optionalString (user.connectionTypes != []) ", allowed_connection_types: ${builtins.toJSON user.connectionTypes}"
    + " }\n";

  # Users grouped by the KV secret that holds their password: one `with secret` block per secret, so
  # the server reads each secret once and vault-access sees every path the template reads.
  usersByVaultPath = groupBy (name: cfg.users.${name}.vault-path) (attrNames cfg.users);

  # toJSON quotes and escapes the password, so any characters are safe in the NATS config.
  authTemplate = ''
    authorization {
      users = [
    ${concatStrings (mapAttrsToList (path: names: ''
        {{ with secret "${path}" }}
        ${concatMapStrings (name: userLine name cfg.users.${name} "{{ ${kvField cfg.users.${name}.passwordField} | toJSON }}") names}{{ end }}
      '')
      usersByVaultPath)}  ]
    }
  '';

  # One pkiCert issuance rendered as ONE file (CA, marker, leaf, marker, key): consul-template issues a
  # separate certificate per template, so a cert and key rendered from two templates would not match.
  # Same layout as fmf.services.nix.nix-grpc-store.
  certMarker = "#--CERT--";
  keyMarker = "#--KEY--";
  pkiArgs = concatMapStringsSep " " (p: "\"${p}\"") (
    ["common_name=${cfg.hostname}" "ttl=${cfg.pki.ttl}"]
    ++ optional (cfg.ipSans != []) "ip_sans=${concatStringsSep "," cfg.ipSans}"
    ++ optional (cfg.altNames != []) "alt_names=${concatStringsSep "," cfg.altNames}"
  );
  tlsTemplate = "{{ with pkiCert \"${cfg.pki.path}\" ${pkiArgs} }}{{ .CA }}${certMarker}\n{{ .Cert }}${keyMarker}\n{{ .Key }}{{ end }}\n";

  # The mount's own CA certificate, preferred as the trust anchor over pkiCert's `.CA`.
  pkiMount = head (splitString "/issue/" cfg.pki.path);

  # Run as nats (ExecStartPre and ExecReload): split and check the certificate, then write the
  # config. Any failure leaves the files in place untouched, so a bad renewal never replaces a
  # working certificate on reload.
  prepare = pkgs.writeShellScript "nats-prepare" ''
    set -euo pipefail
    export PATH=${makeBinPath [pkgs.coreutils pkgs.gawk pkgs.openssl]}
    umask 077
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT

    tls=${vaultFile "tls.pem"}
    auth=${vaultFile "auth.conf"}
    for f in "$tls" "$auth"; do
      [ -s "$f" ] || { echo "$f has not been rendered by vault-agent" >&2; exit 1; }
    done

    awk -v ca="$work/issued-ca.crt" -v cert="$work/server.crt" -v key="$work/server.key" '
      BEGIN { out = ca }
      $0 == "${certMarker}" { out = cert; next }
      $0 == "${keyMarker}"  { out = key;  next }
      { print > out }
    ' "$tls"

    if [ "$(openssl x509 -noout -pubkey -in "$work/server.crt")" != "$(openssl pkey -pubout -in "$work/server.key")" ]; then
      echo "certificate and private key do not match" >&2
      exit 1
    fi

    ca=""
    for cand in ${vaultFile "ca.pem"} "$work/issued-ca.crt"; do
      [ -s "$cand" ] || continue
      if openssl verify -CAfile "$cand" "$work/server.crt" >/dev/null 2>&1; then ca="$cand"; break; fi
    done
    if [ -z "$ca" ]; then
      echo "no CA from ${pkiMount} validates the issued certificate:" >&2
      openssl verify -CAfile "$work/issued-ca.crt" "$work/server.crt" >&2 || true
      exit 1
    fi

    # checkedConf is staticConf, built only once nats-server -t accepted it (see below).
    cat ${checkedConf} "$auth" > "$work/nats.conf"
    for f in server.crt server.key nats.conf; do
      install -m 0600 "$work/$f" ${runDir}/$f.new
      mv -f ${runDir}/$f.new ${runDir}/$f
    done
    install -m 0644 "$ca" ${runDir}/ca.crt.new
    mv -f ${runDir}/ca.crt.new ${runDir}/ca.crt
    echo "nats: $(openssl x509 -noout -subject -enddate -in ${runDir}/server.crt | tr '\n' ' ')"
  '';

  # Build-time check of the assembled config with a throwaway certificate and the same user layout.
  checkedConf = pkgs.runCommand "nats-conf-check" {nativeBuildInputs = [pkgs.nats-server pkgs.openssl];} ''
    d="$PWD/check"
    mkdir -p "$d/store"
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 1 \
      -subj "/CN=${cfg.hostname}" -keyout "$d/server.key" -out "$d/server.crt" 2>/dev/null
    sed -e "s|${runDir}/|$d/|g" -e "s|${nats.dataDir}|$d/store|g" ${staticConf} > "$d/nats.conf"
    cat >> "$d/nats.conf" <<'EOF'
    authorization {
      users = [
    ${concatStrings (mapAttrsToList (name: user: userLine name user "\"check\"") cfg.users)}  ]
    }
    EOF
    nats-server -c "$d/nats.conf" -t
    cp ${staticConf} $out
  '';

  # `nats` with the server, user, password and CA filled in. The password and CA are read from Vault
  # with the caller's own token (VAULT_TOKEN or ~/.vault-token) on each run and handed to natscli
  # through its environment variables, so they are in neither the Nix store, a file, nor `ps`.
  # Anything set already (NATS_URL, NATS_USER, NATS_PASSWORD, NATS_CA) or any flag wins.
  natsClient = pkgs.writeShellApplication {
    name = "nats";
    runtimeInputs = [pkgs.vault-bin pkgs.coreutils pkgs.findutils];
    text = ''
      export VAULT_ADDR="''${VAULT_ADDR:-${cfg.vault-address}}"
      if [ -z "''${NATS_CA:-}" ]; then
        dir="''${XDG_RUNTIME_DIR:-/tmp}/nats-cli-$(id -u)"
        [ -d "$dir" ] || mkdir -m 0700 "$dir"
        NATS_CA="$dir/ca.pem"
        # The CA is public; re-read it once a day.
        if [ ! -s "$NATS_CA" ] || [ -n "$(find "$NATS_CA" -mmin +1440)" ]; then
          vault read -field=certificate ${pkiMount}/cert/ca > "$NATS_CA.new"
          mv -f "$NATS_CA.new" "$NATS_CA"
        fi
      fi
      if [ -z "''${NATS_PASSWORD:-}" ]; then
        NATS_PASSWORD="$(vault kv get -field=${cfg.client.passwordField} ${cfg.vault-path})"
      fi
      export NATS_CA NATS_PASSWORD
      export NATS_URL="''${NATS_URL:-${cfg.client.url}}"
      export NATS_USER="''${NATS_USER:-${cfg.client.user}}"
      exec ${pkgs.natscli}/bin/nats "$@"
    '';
  };
in
  (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
    options.fmf.services.data.nats = with types; {
      enable = mkEnableOption "NATS server with JetStream, TLS from Vault PKI and users from Vault";

      hostname = mkOption {
        type = str;
        example = "nats.lan.example.com";
        description = "Name clients connect to: the certificate's common name.";
      };
      ipSans = mkOpt (listOf str) [] "IP addresses added to the certificate (Vault role needs allow_ip_sans).";
      altNames = mkOpt (listOf str) [] "Extra DNS names added to the certificate (the Vault role must allow them).";

      port = mkOpt port 4222 "Client port (TLS required).";
      openFirewall = mkBoolOpt false "Open the client port (and the MQTT port when mqtt.enable is set).";

      mqtt = {
        enable = mkBoolOpt false "Accept MQTT 3.1.1 clients on their own TLS listener. Topics become NATS subjects (a/b -> a.b); users and permissions are the same as for NATS clients.";
        port = mkOpt port 8883 "MQTT port (TLS required, same certificate as the client port).";
      };
      dataDir = mkOpt str "/var/lib/nats" "JetStream storage directory.";

      jetstream = {
        maxMemory = mkOpt str "1G" "JetStream memory store limit (max_memory_store).";
        maxFile = mkOpt str "20G" "JetStream file store limit (max_file_store).";
      };

      users = mkOption {
        type = attrsOf (submodule ({name, ...}: {
          options = {
            vault-path = mkOpt str cfg.vault-path "Logical Vault KV path holding this user's password. Give a service user its own secret so the host running that service can read its password and nothing else.";
            passwordField = mkOpt str "${name}_password" "Field of the Vault KV secret (vault-path) holding this user's password.";
            permissions = mkOpt attrs {} "NATS permissions block for this user (publish/subscribe allow/deny). Empty: everything.";
            connectionTypes = mkOpt (listOf (enum ["STANDARD" "WEBSOCKET" "LEAFNODE" "LEAFNODE_WS" "MQTT" "MQTT_WS" "IN_PROCESS"])) [] "Connection types this user may use (allowed_connection_types), for example [\"MQTT\"] for a device. Empty: all.";
          };
        }));
        default = {admin = {};};
        description = "NATS users; their passwords come from Vault. The attribute name is the user name.";
      };

      settings = mkOpt attrs {} "Extra nats-server settings, merged over the generated ones (services.nats.settings). No credentials: they end up in the Nix store.";

      pki = {
        path = mkOpt str "nats-pki/issue/nats-server" "Vault PKI issue path (mount/issue/role) for the server certificate. The CA is read from <mount>/cert/ca.";
        ttl = mkOpt str "72h" "Certificate lifetime. vault-agent renews it before expiry and nats-server reloads it.";
      };

      vault-path = mkOpt str "secret/campground/nats" "Logical Vault KV path holding the user passwords (one field per user, see users.<name>.passwordField).";
      kvVersion = mkOpt (enum ["v1" "v2"]) "v2" "Vault KV version.";
      role-id = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.role-id or "/var/lib/vault/nats/role-id") "Absolute path to the Vault AppRole role-id file.";
      secret-id = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.secret-id or "/var/lib/vault/nats/secret-id") "Absolute path to the Vault AppRole secret-id file.";
      vault-address = mkOpt str (config.fmf.services.identity.vault-agent.settings.vault.address or "https://vault.lan.aicampground.com") "Vault server address.";

      client = {
        enable = mkEnableOption "a `nats` command preconfigured for this NATS server (password and CA read from Vault with the caller's own token on every run; nothing secret on disk)";
        url = mkOption {
          type = str;
          example = "tls://nats.lan.example.com:4222";
          description = "Server URL the command connects to.";
        };
        user = mkOpt str "admin" "NATS user the command logs in as.";
        passwordField = mkOpt str "${cfg.client.user}_password" "Field of the Vault KV secret (vault-path) holding that user's password.";
      };
    };

    config = mkMerge [
      (mkIf cfg.client.enable {
        environment.systemPackages = [natsClient];
      })
      (mkIf cfg.enable {
        assertions = [
          {
            assertion = cfg.users != {};
            message = "fmf.services.data.nats.users must list at least one user.";
          }
          {
            assertion = config.fmf.services.identity.vault-agent.enable;
            message = "fmf.services.data.nats needs fmf.services.identity.vault-agent.enable = true (certificate and passwords come from Vault).";
          }
        ];

        services.nats = {
          enable = true;
          jetstream = true;
          serverName = config.networking.hostName;
          inherit (cfg) port dataDir;
          settings = let
            tls = {
              cert_file = "${runDir}/server.crt";
              key_file = "${runDir}/server.key";
              timeout = 2;
            };
          in
            recursiveUpdate ({
                jetstream = {
                  max_memory_store = cfg.jetstream.maxMemory;
                  max_file_store = cfg.jetstream.maxFile;
                };
                inherit tls;
              }
              # MQTT keeps its sessions and retained messages in JetStream and needs server_name
              # (both set above through services.nats).
              // optionalAttrs cfg.mqtt.enable {
                mqtt = {
                  inherit (cfg.mqtt) port;
                  inherit tls;
                };
              })
            cfg.settings;
        };

        systemd.services.nats = {
          # Ordered after the files exist; the sidecar is what renders them.
          unitConfig.RequiresMountsFor = [cfg.dataDir];
          serviceConfig = {
            RuntimeDirectory = "nats";
            RuntimeDirectoryMode = "0700";
            ExecStartPre = ["${prepare}"];
            ExecStart = mkForce "${pkgs.nats-server}/bin/nats-server -c ${runDir}/nats.conf";
            # A renewed certificate or changed users: rebuild the files, then let nats-server re-read them.
            ExecReload = mkForce ["${prepare}" "${pkgs.coreutils}/bin/kill -HUP $MAINPID"];
            # vault-agent's sidecar shares this unit's /tmp; keep the user namespace the host's so the
            # files it chowns to nats are nats here too.
            PrivateUsers = mkForce false;
          };
        };

        networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall ([cfg.port] ++ optional cfg.mqtt.enable cfg.mqtt.port);

        fmf.services.identity.vault-agent.services.nats = {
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
          secrets.file = {
            change-action = "reload";
            files = {
              "tls.pem" = {
                text = tlsTemplate;
                permissions = "0400";
              };
              "ca.pem" = {
                text = ''
                  {{ with secret "${pkiMount}/cert/ca" }}{{ .Data.certificate }}{{ end }}
                '';
                permissions = "0400";
              };
              "auth.conf" = {
                text = authTemplate;
                permissions = "0400";
              };
            };
          };
        };
      })
    ];
  }
