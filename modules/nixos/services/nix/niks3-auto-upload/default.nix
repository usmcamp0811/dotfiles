{
  lib,
  config,
  pkgs,
  inputs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.nix.niks3-auto-upload;

  # Must exactly match the systemd service name defined by upstream's
  # niks3-auto-upload module: nixos-vault-service only "infects" (adds the
  # sidecar dependency + shared PrivateTmp namespace to) a systemd unit whose
  # name matches the vault-agent service name.
  vaultAgentName = "niks3-auto-upload";

  # Where nixos-vault-service renders `secrets.file.files."auth-token"`
  # (its `${secretFilesRoot}${name}` convention, secretFilesRoot =
  # "/tmp/detsys-vault/"). Kept as a plain string constant for the same
  # reason as in fmf.services.nix.niks3: looking it up via
  # config.fmf.services.identity.vault-agent.services.<name>... would force an
  # attribute that only exists once this module's own config block below
  # registers it.
  vaultTokenFilePath = "/tmp/detsys-vault/auth-token";

  usesVault = cfg.authTokenFile == null;

  resolvedAuthTokenFile =
    if usesVault
    then vaultTokenFilePath
    else cfg.authTokenFile;

  vaultSecretTemplate = path: kvVersion: field: ''
    {{ with secret "${path}" }}{{ if eq "${kvVersion}" "v1" }}{{ .Data.${field} }}{{ else }}{{ .Data.data.${field} }}{{ end }}{{ end }}
  '';
in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  imports = [inputs.niks3.nixosModules.niks3-auto-upload];

  options.fmf.services.nix.niks3-auto-upload = with types; {
    enable =
      mkBoolOpt false
      ''
        Automatically upload every locally built store path to a niks3 binary
        cache server via Nix's post-build-hook (a thin, Vault-fed wrapper
        around upstream's services.niks3-auto-upload).
      '';

    serverUrl =
      mkOpt (nullOr str) null
      ''URL of the niks3 server to upload to (e.g. "http://192.168.50.176:5751"). Required.'';

    authTokenFile =
      mkOpt (nullOr path) null
      "Explicit path to a file holding the niks3 API token, bypassing Vault.";

    debug =
      mkBoolOpt false
      "Enable debug logging in the upload daemon.";

    settings =
      mkOpt attrs {}
      ''
        Raw services.niks3-auto-upload configuration merged on top of what
        this module generates. Escape hatch for options not curated here,
        e.g. batchSize, maxConcurrentUploads, idleExitTimeout or mtls.
      '';

    role-id =
      mkOpt str config.fmf.services.identity.vault-agent.settings.vault.role-id
      "Absolute path to the Vault role-id.";

    secret-id =
      mkOpt str config.fmf.services.identity.vault-agent.settings.vault.secret-id
      "Absolute path to the Vault secret-id.";

    # Defaults deliberately point at the SAME Vault secret/field the niks3
    # server itself (fmf.services.nix.niks3) reads its API token from: niks3 has
    # a single static API token, so clients authenticate with that one.
    vault-path =
      mkOpt str "secret/campground/niks3"
      "Vault KV path holding the niks3 API token.";

    vault-field =
      mkOpt str "api_token"
      "Field within vault-path that holds the niks3 API token.";

    kvVersion = mkOption {
      type = enum ["v1" "v2"];
      default = "v2";
      description = "Vault KV store version.";
    };

    vault-address = mkOption {
      type = str;
      default = config.fmf.services.identity.vault-agent.settings.vault.address;
      description = "Vault server address.";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.serverUrl != null;
        message = "fmf.services.nix.niks3-auto-upload.serverUrl must be set when fmf.services.nix.niks3-auto-upload.enable = true.";
      }
    ];

    services.niks3-auto-upload = mkMerge [
      {
        enable = true;
        serverUrl = cfg.serverUrl;
        authTokenFile = resolvedAuthTokenFile;
        debug = cfg.debug;
      }
      cfg.settings
    ];

    # The sidecar only reports ready once the token file is rendered; bound that
    # wait so a Vault problem cannot hold up a switch or boot.
    systemd.services."detsys-vaultAgent-${vaultAgentName}" = mkIf usesVault {
      serviceConfig.TimeoutStartSec = "60s";
      # The sidecar creates /tmp/detsys-vault as root:root 0750 and hands it only to
      # the service's User=/Group=, which a DynamicUser does not have. Without this,
      # reading the token fails ("open /tmp/detsys-vault/auth-token: permission
      # denied"). Traverse-only (0711) is enough for the 0444 token. The directory
      # exists only in the PrivateTmp that niks3-auto-upload shares with this
      # sidecar, so no other unit can reach it. A static Group= does not work: with
      # DynamicUser, systemd fails with 217/USER when a group of the user's name exists.
      serviceConfig.ExecStartPost = "${pkgs.coreutils}/bin/chmod 0711 /tmp/detsys-vault";
    };

    # The Vault token lives in the PrivateTmp shared with the vault-agent sidecar. systemd resolves
    # LoadCredential= in the host namespace, where that file does not exist (243/CREDENTIALS), so
    # read it in place instead of through LoadCredential.
    # Mirrors the upstream niks3 module's LoadCredential/ExecStart (nix/nixosModules/niks3-auto-upload.nix)
    # with only the auth token changed; recheck this when bumping niks3.
    systemd.services.niks3-auto-upload.serviceConfig = let
      up = config.services.niks3-auto-upload;
      idleStr =
        if up.idleExitTimeout == 0
        then "0"
        else "${toString up.idleExitTimeout}s";
    in
      mkIf usesVault {
        LoadCredential = mkForce (
          lib.optionals up.mtls.enable [
            "client-cert:${up.mtls.clientCert}"
            "client-key:${up.mtls.clientKey}"
          ]
          ++ lib.optional (up.mtls.enable && up.mtls.caCert != null) "ca-cert:${up.mtls.caCert}"
        );
        ExecStart = mkForce (lib.concatStringsSep " " (
          [
            (lib.getExe' up.package "niks3-hook")
            "serve"
            "--server-url"
            (lib.escapeShellArg up.serverUrl)
            "--auth-token-path"
            vaultTokenFilePath
            "--socket"
            (lib.escapeShellArg up.socketPath)
            "--batch-size"
            (toString up.batchSize)
            "--idle-exit-timeout"
            idleStr
            "--max-concurrent-uploads"
            (toString up.maxConcurrentUploads)
            "--db-path"
            "/var/lib/niks3-hook/upload-queue.db"
          ]
          ++ lib.optional up.verifyS3Integrity "--verify-s3-integrity"
          ++ lib.optional up.debug "--debug"
          ++ lib.optionals up.mtls.enable ["--client-cert" "%d/client-cert" "--client-key" "%d/client-key"]
          ++ lib.optionals (up.mtls.enable && up.mtls.caCert != null) ["--ca-cert" "%d/ca-cert"]
        ));
      };

    fmf.services.identity.vault-agent.services.${vaultAgentName} = mkIf usesVault {
      settings = {
        vault.address = cfg.vault-address;

        auto_auth = {
          method = [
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
      };

      # `secrets.file` (not `secrets.environment`): upstream's daemon takes the
      # token as a *file path* (--auth-token-path). The upload daemon is
      # socket-activated and exits when idle, and its client re-reads and
      # trims this file itself, so a rotated token is picked up without
      # restarting anything -- hence change-action = "none".
      secrets.file = {
        change-action = "none";

        # Only niks3-auto-upload and its sidecar share this PrivateTmp; its DynamicUser must read it.
        # The file is world-readable; the sidecar makes its directory traverse-only (0711).
        files."auth-token".permissions = "0444";
        files."auth-token".text =
          vaultSecretTemplate cfg.vault-path cfg.kvVersion cfg.vault-field;
      };
    };
  };
}
