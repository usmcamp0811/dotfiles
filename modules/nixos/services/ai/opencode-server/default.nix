{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.ai.opencode-server;

  watchdog = import ./watchdog.nix {
    inherit pkgs lib;
    systemd = config.systemd.package;
  };
  wd = cfg.watchdog;
  # the server listens on a wildcard address: probe it over loopback
  probeHost =
    if elem cfg.address ["0.0.0.0" "::" "[::]" ""]
    then "127.0.0.1"
    else if hasInfix ":" cfg.address
    then "[${cfg.address}]"
    else cfg.address;
  probeUrl = "http://${probeHost}:${toString cfg.port}${wd.path}";
  server = "${cfg.package}/bin/opencode serve --hostname ${escapeShellArg cfg.address} --port ${toString cfg.port} ${escapeShellArgs cfg.extraArgs}";
  home = config.users.users.${cfg.user}.home;
  claudeStateDir = cfg.claudeAgent.configDir;
  claude = import ./claude-agent.nix {
    inherit pkgs;
    inherit (cfg.claudeAgent) package;
    stateDir = claudeStateDir;
    credentialVars = attrNames cfg.environmentFiles;
  };

  # The Vault Agent sidecar renders the password into an EnvironmentFile as OPENCODE_SERVER_PASSWORD
  # (the navidrome pattern). OpenCode 2 reads OPENCODE_PASSWORD; without one it invents a random
  # password the clients cannot know. systemd parses quotes/backslashes in env files, so the launcher
  # refuses to start unless the value is present, long enough and made of plain characters only.
  launcher = pkgs.writeShellScript "opencode-server-start" ''
    set -eu

    # Same tools an interactive login of the user has (git, rg, nix, ...).
    export PATH="/etc/profiles/per-user/${cfg.user}/bin:/run/wrappers/bin:/run/current-system/sw/bin:$PATH"

    password="''${OPENCODE_SERVER_PASSWORD:-}"
    if [ "''${#password}" -lt ${toString cfg.minPasswordLength} ]; then
      echo "opencode-server: Vault password missing or shorter than ${toString cfg.minPasswordLength} characters; refusing to start without authentication" >&2
      exit 1
    fi
    case "$password" in
      *[!A-Za-z0-9._~+/=-]*)
        echo "opencode-server: password may only contain A-Za-z0-9 . _ ~ + / = - (use e.g. openssl rand -hex 32)" >&2
        exit 1
        ;;
    esac
    export OPENCODE_PASSWORD="$password"
    # Used only by the watchdog probe; OpenCode 2's basic-auth user is always "opencode".
    export OPENCODE_SERVER_USERNAME=${escapeShellArg cfg.username}

    # Provider credentials read at process start (never from the Nix store). A missing file
    # must not stop unrelated providers from working.
    ${concatStringsSep "\n" (mapAttrsToList (name: file: ''
        if [ -r ${escapeShellArg file} ]; then
          export ${name}="$(< ${escapeShellArg file})"
        fi
      '')
      cfg.environmentFiles)}

    ${optionalString cfg.claudeAgent.enable ''
      export CLAUDE_CONFIG_DIR=${escapeShellArg claudeStateDir}
      export OPENCODE_CLAUDE_PATH=${claude}/bin/claude
      ${pkgs.coreutils}/bin/install -d -m 0700 -- "$CLAUDE_CONFIG_DIR"
    ''}

    exec ${
      if wd.enable
      then watchdog.wrap (wd // {url = probeUrl;}) server
      else server
    }
  '';
in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.ai.opencode-server = with types; {
    enable = mkEnableOption "OpenCode headless server (opencode serve) protected by HTTP basic auth";

    package = mkOption {
      type = package;
      default = pkgs.llm-agents.opencode;
      defaultText = literalExpression "pkgs.llm-agents.opencode";
      description = "OpenCode package. Keep it equal to the clients' version.";
    };

    user = mkOption {
      type = strMatching "[a-z_][a-zA-Z0-9_-]*";
      default = config.fmf.user.name;
      defaultText = literalExpression "config.fmf.user.name";
      description = "Account the server (and every command the agent runs) executes as. Must already exist.";
    };

    rootDir =
      mkOpt str "/home/${cfg.user}/code"
      "Working directory of the server: the directory clients land in unless they ask for another one.";

    address = mkOpt str "0.0.0.0" "Address to listen on.";
    port = mkOpt port 4096 "TCP port to listen on.";
    openFirewall = mkBoolOpt false "Whether to open the firewall for the server port.";

    username = mkOpt str "opencode" "HTTP basic auth user name. OpenCode 2 fixes it to `opencode`; other values are rejected.";
    minPasswordLength = mkOpt ints.positive 16 "The server refuses to start with a shorter password.";

    environmentFiles = mkOption {
      type = attrsOf str;
      default = let
        llama = config.fmf.services.ai.llama-cpp-client;
        strata = config.fmf.services.ai.strata-client;
        cf = config.fmf.services.nix.crystal-forge-mcp-client;
      in
        optionalAttrs llama.enable {LLAMA_CPP_API_KEY = llama.apiKeyFile;}
        // optionalAttrs strata.enable {STRATA_API_KEY = strata.apiKeyFile;}
        // optionalAttrs cf.enable {${cf.envVar} = cf.tokenFile;};
      defaultText = literalExpression "the credential file of every enabled client: llama-cpp-client (LLAMA_CPP_API_KEY), strata-client (STRATA_API_KEY), crystal-forge-mcp-client (its envVar)";
      description = ''
        Environment variable name -> runtime file whose content becomes its value, read when the
        server starts. Needed because the server, not the attached client, talks to the model
        providers and MCP servers, so it needs their credentials. Setting it replaces the default.
      '';
    };

    extraArgs = mkOpt (listOf str) [] "Extra arguments for `opencode serve`.";

    claudeAgent = {
      enable = mkEnableOption "server-side Claude Agent using the service user's Claude subscription login";
      package = mkOption {
        type = package;
        default = pkgs.llm-agents.claude-code;
        defaultText = literalExpression "pkgs.llm-agents.claude-code";
        description = "Claude Code package used by the native OpenCode provider and for administrative sign-in.";
      };
      configDir = mkOption {
        type = str;
        readOnly = true;
        default = "${config.users.users.${cfg.user}.home}/.local/state/opencode-claude";
        defaultText = literalExpression ''"''${config.users.users.<user>.home}/.local/state/opencode-claude"'';
        description = ''
          Claude Code configuration directory (CLAUDE_CONFIG_DIR) that holds the server's Claude login.
          Read-only: other services, such as fmf.services.ai.paseo-server, read it to share the same login.
        '';
      };
    };

    watchdog = {
      enable =
        mkBoolOpt true
        "Restart the server when it is still running but no longer answering (a hang), which Restart=on-failure cannot see. systemd's watchdog, fed by an authenticated health probe.";
      path = mkOpt str "/api/info" "Path probed. Any 2xx answer, with the server's own credentials, counts as healthy (OpenCode 2 answers 503 while starting).";
      interval = mkOpt ints.positive 30 "Seconds between probes.";
      timeout = mkOpt ints.positive 15 "Seconds a probe may take before it counts as failed. Generous on purpose: a busy machine must not look like a dead server.";
      failures = mkOpt ints.positive 4 "Probes in a row that may fail before systemd restarts the server. With the defaults a hang is acted on after about three minutes.";
      startupGrace = mkOpt ints.positive 120 "Seconds the server may take to start answering; the unit is not `active` until it does.";
    };

    role-id =
      mkOpt str config.fmf.services.identity.vault-agent.settings.vault.role-id
      "Absolute path to the Vault role-id";
    secret-id =
      mkOpt str config.fmf.services.identity.vault-agent.settings.vault.secret-id
      "Absolute path to the Vault secret-id";
    vault-path =
      mkOpt str "secret/campground/opencode-server"
      "The Vault path to the KV holding the server password (key: password).";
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
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = hasAttr cfg.user config.users.users;
        message = "fmf.services.ai.opencode-server: user ${cfg.user} must already exist.";
      }
      {
        assertion = hasPrefix "/" cfg.rootDir;
        message = "fmf.services.ai.opencode-server: rootDir must be an absolute path.";
      }
      {
        assertion = config.fmf.services.identity.vault-agent.enable;
        message = "fmf.services.ai.opencode-server requires fmf.services.identity.vault-agent.enable.";
      }
      {
        assertion = cfg.username == "opencode";
        message = "fmf.services.ai.opencode-server: OpenCode 2 only accepts the basic-auth user `opencode`.";
      }
    ] ++ optionals cfg.claudeAgent.enable [
      {
        assertion = hasPrefix "/" home && home != "/var/empty" && home != "/";
        message = "fmf.services.ai.opencode-server.claudeAgent needs a persistent, writable service user home.";
      }
      {
        assertion = versionAtLeast (getVersion cfg.package) "2.2.3";
        message = "fmf.services.ai.opencode-server.claudeAgent requires OpenCode 2.2.3 or later.";
      }
      {
        assertion = versionAtLeast (getVersion cfg.claudeAgent.package) "2.1.248";
        message = "fmf.services.ai.opencode-server.claudeAgent requires Claude Code 2.1.248 or later.";
      }
    ];

    networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall [cfg.port];
    # Operator login uses the same pinned Claude Code as the server.
    environment.systemPackages = optional cfg.claudeAgent.enable cfg.claudeAgent.package;

    systemd.services.opencode-server = {
      description = "OpenCode headless server";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      after = [
        "network-online.target"
        # The user's opencode config (home-manager) and runtime secret copies must exist first.
        "home-manager-${cfg.user}.service"
        "user-secrets-${cfg.user}.service"
      ];
      # rootDir may be a separate mount (virtiofs share, ...).
      unitConfig.RequiresMountsFor = [cfg.rootDir] ++ optional cfg.claudeAgent.enable home;
      serviceConfig =
        {
          User = cfg.user;
          WorkingDirectory = cfg.rootDir;
          ExecStart = launcher;
          Restart = "on-failure";
          RestartSec = 5;
          NoNewPrivileges = true;
        }
        // optionalAttrs wd.enable (watchdog.serviceConfig wd);
    };

    fmf.services.identity.vault-agent.services.opencode-server = {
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
      secrets.environment.templates.opencode-server = {
        text = ''
          OPENCODE_SERVER_PASSWORD={{ with secret "${cfg.vault-path}" }}{{ if eq "${cfg.kvVersion}" "v1" }}{{ .Data.password }}{{ else }}{{ .Data.data.password }}{{ end }}{{ end }}
        '';
      };
    };
  };
}
