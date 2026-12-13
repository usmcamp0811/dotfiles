{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.ai.paseo-server;
  home = config.users.users.${cfg.user}.home;

  # Variables that would make Claude Code or Codex bill an API account instead of the subscription
  # login. The launcher removes them from the daemon environment, which Paseo passes to every agent.
  billingVars = ["ANTHROPIC_API_KEY" "ANTHROPIC_AUTH_TOKEN" "OPENAI_API_KEY"];

  settingsFile = (pkgs.formats.json {}).generate "paseo-settings.json" cfg.settings;

  # The vault-agent sidecar renders PASEO_PASSWORD into the unit's EnvironmentFile (the opencode-server
  # pattern). Paseo hashes it at startup; without it, anyone who reaches the port controls the agents.
  launcher = pkgs.writeShellScript "paseo-server-start" ''
    set -eu

    # Pinned agent runtimes first, then the tools an interactive login of the user has (git, nix, ssh, ...).
    export PATH="${concatStringsSep ":" (map (p: "${getBin p}/bin") cfg.runtimePackages ++ ["/etc/profiles/per-user/${cfg.user}/bin" "/run/wrappers/bin" "/run/current-system/sw/bin"])}:$PATH"

    password="''${PASEO_PASSWORD:-}"
    if [ "''${#password}" -lt ${toString cfg.minPasswordLength} ]; then
      echo "paseo-server: Vault password missing or shorter than ${toString cfg.minPasswordLength} characters; refusing to start without authentication" >&2
      exit 1
    fi
    case "$password" in
      *[!A-Za-z0-9._~+/=-]*)
        echo "paseo-server: password may only contain A-Za-z0-9 . _ ~ + / = - (use e.g. openssl rand -hex 32)" >&2
        exit 1
        ;;
    esac

    # Provider credentials read at process start (never from the Nix store). A missing file
    # must not stop unrelated providers from working.
    ${concatStringsSep "\n" (mapAttrsToList (name: file: ''
        if [ -r ${escapeShellArg file} ]; then
          export ${name}="$(< ${escapeShellArg file})"
        fi
      '')
      cfg.environmentFiles)}

    # Subscription logins only: never let an inherited API key take precedence over them.
    unset -v ${escapeShellArgs billingVars}

    umask 077
    ${pkgs.coreutils}/bin/install -d -m 0700 -- "$PASEO_HOME"
    ${optionalString (cfg.claudeConfigDir != null) ''
      ${pkgs.coreutils}/bin/install -d -m 0700 -- "$CLAUDE_CONFIG_DIR"
    ''}

    # Merge the declared settings into config.json. Declared keys win; everything else that the
    # apps or `paseo daemon config set` wrote is kept. An unreadable file stops the start here.
    config_file="$PASEO_HOME/config.json"
    [ -s "$config_file" ] || echo '{}' > "$config_file"
    if ! ${pkgs.jq}/bin/jq --slurpfile declared ${settingsFile} '. * $declared[0]' "$config_file" > "$config_file.new"; then
      rm -f -- "$config_file.new"
      echo "paseo-server: $config_file is not valid JSON; fix or move it, then restart" >&2
      exit 1
    fi
    mv -- "$config_file.new" "$config_file"

    exec ${cfg.package}/bin/paseo-server
  '';
in
  (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
    options.fmf.services.ai.paseo-server = with types; {
      enable = mkEnableOption "Paseo daemon (paseo-server) for remote agent sessions, protected by a password";

      package = mkOption {
        type = package;
        default = pkgs.llm-agents.paseo;
        defaultText = literalExpression "pkgs.llm-agents.paseo";
        description = "Paseo package. Keep it equal to the clients' version.";
      };

      user = mkOption {
        type = strMatching "[a-z_][a-zA-Z0-9_-]*";
        default = config.fmf.user.name;
        defaultText = literalExpression "config.fmf.user.name";
        description = "Account the daemon (and every agent it starts) runs as. Must already exist; its home must be persistent.";
      };

      dataDir =
        mkOpt str "${home}/.paseo"
        "PASEO_HOME: daemon state, agent history, config.json, daemon.log and Paseo-managed worktrees.";

      workspaceDir =
        mkOpt str "${home}/code"
        "Working directory of the daemon. Projects are opened by path, so they must exist on this host.";

      address = mkOpt str "127.0.0.1" "Address to listen on. Use a private or VPN address; never a public one.";
      port = mkOpt port 6767 "TCP port to listen on.";
      openFirewall = mkBoolOpt false "Whether to open the firewall for the daemon port.";

      hostnames = mkOpt (listOf str) [] ''
        Extra DNS names clients may use in the Host header (PASEO_HOSTNAMES). IP addresses and
        localhost are always accepted. A leading dot matches a domain and its subdomains.
      '';

      relay.enable = mkBoolOpt false ''
        Allow Paseo's hosted relay (relay.paseo.sh) for access without a direct connection. Off: the
        daemon accepts direct connections only and makes no relay connection (PASEO_RELAY_ENABLED).
      '';

      webUI.enable = mkBoolOpt false ''
        Serve the browser client from the daemon port (PASEO_WEB_UI_ENABLED). The static files load
        without the password; the API and WebSocket still require it.
      '';

      minPasswordLength = mkOpt ints.positive 16 "The daemon refuses to start with a shorter password.";

      runtimePackages = mkOption {
        type = listOf package;
        default = with pkgs.llm-agents; [claude-code codex opencode];
        defaultText = literalExpression "with pkgs.llm-agents; [claude-code codex opencode]";
        description = ''
          Agent CLIs on the daemon's PATH, ahead of the user's profile. Also installed system-wide so
          the service user can sign in with the same versions (`claude auth login`, `codex login`).
        '';
      };

      claudeConfigDir = mkOption {
        type = nullOr str;
        default = null;
        example = literalExpression "config.fmf.services.ai.opencode-server.claudeAgent.configDir";
        description = ''
          CLAUDE_CONFIG_DIR for Claude Code agents. Set it to share another service's Claude login.
          Null uses Claude Code's default (~/.claude of the service user).
        '';
      };

      environmentFiles = mkOption {
        type = attrsOf str;
        default = {};
        example = literalExpression "config.fmf.services.ai.opencode-server.environmentFiles";
        description = ''
          Environment variable name -> runtime file whose content becomes its value, read when the
          daemon starts. Paseo passes them to every agent it launches (for example the keys of
          OpenCode's local model providers). Never point this at a billable Anthropic or OpenAI API key.
        '';
      };

      environment = mkOpt (attrsOf str) {} ''
        Extra non-secret environment for the daemon, for example `PASEO_LOG_LEVEL = "debug"`.
        Values end up in the Nix store: never put a password or key here.
      '';

      settings = mkOption {
        type = (pkgs.formats.json {}).type;
        default = {};
        description = ''
          Keys merged into $PASEO_HOME/config.json at every start (declared keys win, other keys
          are kept). Schema: Paseo's `PersistedConfigSchema`. Values end up in the Nix store: no secrets.
        '';
      };

      vault-path = mkOption {
        type = str;
        example = "secret/example/paseo-server";
        description = "The Vault path to the KV holding the daemon password (key: password).";
      };
      kvVersion = mkOption {
        type = enum ["v1" "v2"];
        default = "v2";
        description = "KV store version";
      };
      role-id =
        mkOpt str config.fmf.services.identity.vault-agent.settings.vault.role-id
        "Absolute path to the Vault role-id";
      secret-id =
        mkOpt str config.fmf.services.identity.vault-agent.settings.vault.secret-id
        "Absolute path to the Vault secret-id";
      vault-address = mkOption {
        type = str;
        default = config.fmf.services.identity.vault-agent.settings.vault.address;
        description = "The address of your Vault";
      };
    };

    config = mkIf cfg.enable {
      assertions = [
        {
          assertion = hasAttr cfg.user config.users.users;
          message = "fmf.services.ai.paseo-server: user ${cfg.user} must already exist.";
        }
        {
          assertion = all (hasPrefix "/") ([cfg.dataDir cfg.workspaceDir] ++ optional (cfg.claudeConfigDir != null) cfg.claudeConfigDir);
          message = "fmf.services.ai.paseo-server: dataDir, workspaceDir and claudeConfigDir must be absolute paths.";
        }
        {
          assertion = config.fmf.services.identity.vault-agent.enable;
          message = "fmf.services.ai.paseo-server requires fmf.services.identity.vault-agent.enable (the password comes from Vault).";
        }
        {
          assertion = !(any (name: elem name billingVars) (attrNames cfg.environmentFiles ++ attrNames cfg.environment));
          message = "fmf.services.ai.paseo-server: ${concatStringsSep ", " billingVars} would replace the subscription logins; do not set them.";
        }
      ];

      # Don't let the helper OpenCode server that Paseo starts share the data directory (sessions database,
      # connected integrations) of another OpenCode server run by the same user, and don't let Paseo install its
      # bridge plugin into that user's global OpenCode configuration. With a provider-specific XDG_DATA_HOME,
      # Paseo always starts its own helper (upstream docs/custom-providers.md); the OpenCode config is still read.
      fmf.services.ai.paseo-server.settings.agents.providers.opencode.env.XDG_DATA_HOME =
        mkDefault "${cfg.dataDir}/opencode-data";

      networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall [cfg.port];
      # The service user signs in to Claude Code and Codex with the same pinned versions.
      environment.systemPackages = [cfg.package] ++ cfg.runtimePackages;

      systemd.services.paseo-server = {
        description = "Paseo daemon";
        wantedBy = ["multi-user.target"];
        wants = ["network-online.target"];
        after = [
          "network-online.target"
          # The user's tool configuration (home-manager) and runtime secret copies must exist first.
          "home-manager-${cfg.user}.service"
          "user-secrets-${cfg.user}.service"
        ];
        # The state and the projects may be separate mounts (virtiofs share, ...).
        unitConfig.RequiresMountsFor = [cfg.dataDir cfg.workspaceDir];
        environment =
          {
            PASEO_HOME = cfg.dataDir;
            PASEO_LISTEN = "${cfg.address}:${toString cfg.port}";
            PASEO_RELAY_ENABLED = boolToString cfg.relay.enable;
            PASEO_WEB_UI_ENABLED = boolToString cfg.webUI.enable;
          }
          // optionalAttrs (cfg.hostnames != []) {PASEO_HOSTNAMES = concatStringsSep "," cfg.hostnames;}
          // optionalAttrs (cfg.claudeConfigDir != null) {CLAUDE_CONFIG_DIR = cfg.claudeConfigDir;}
          // cfg.environment;
        serviceConfig = {
          User = cfg.user;
          WorkingDirectory = cfg.workspaceDir;
          ExecStart = launcher;
          Restart = "on-failure";
          RestartSec = 5;
          NoNewPrivileges = true;
          # The daemon stops its agents within 10 s of SIGTERM.
          KillSignal = "SIGTERM";
          TimeoutStopSec = 20;
        };
      };

      fmf.services.identity.vault-agent.services.paseo-server = {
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
        secrets.environment.templates.paseo-server = {
          text = ''
            PASEO_PASSWORD={{ with secret "${cfg.vault-path}" }}{{ if eq "${cfg.kvVersion}" "v1" }}{{ .Data.password }}{{ else }}{{ .Data.data.password }}{{ end }}{{ end }}
          '';
        };
      };
    };
  }
