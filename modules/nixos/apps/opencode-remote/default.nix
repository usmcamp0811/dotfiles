{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.apps.opencode-remote;

  # Keeps the remote client alive across server outages: notifies when the server stops answering and
  # reconnects when it is back (see attach-loop.sh).
  attachLoop = pkgs.writeShellScript "opencode-remote-attach-loop"
    (builtins.replaceStrings ["@curl@"] ["${pkgs.curl}/bin/curl"] (builtins.readFile ./attach-loop.sh));

  wrapper = pkgs.writeShellScriptBin cfg.command ''
    set -eu

    url="''${OPENCODE_REMOTE_URL:-${cfg.url}}"
    password_file=${escapeShellArg cfg.passwordFile}

    if [ ! -r "$password_file" ]; then
      echo "${cfg.command}: cannot read $password_file" >&2
      echo "${cfg.command}: the Vault-rendered password is missing (check: systemctl status user-secrets-${cfg.user})" >&2
      exit 1
    fi
    OPENCODE_PASSWORD="$(< "$password_file")"
    # The client reads OPENCODE_PASSWORD; the health probe uses the two OPENCODE_SERVER_* names.
    export OPENCODE_PASSWORD OPENCODE_SERVER_PASSWORD="$OPENCODE_PASSWORD"
    export OPENCODE_SERVER_USERNAME=${escapeShellArg cfg.username}

    # OpenCode 2 opens the client's working directory on the server, so the path must exist on
    # both hosts. An explicit --dir from the caller wins.
    dir=${escapeShellArg cfg.rootDir}
    ${optionalString cfg.followCwd ''
      # The server sees this tree at the same path, so stay in the current project.
      case "$PWD/" in
        "$dir"/*) dir="$PWD" ;;
      esac
    ''}
    args=()
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --dir) dir="''${2:?${cfg.command}: --dir needs a directory}"; shift 2 ;;
        --dir=*) dir="''${1#--dir=}"; shift ;;
        *) args+=("$1"); shift ;;
      esac
    done
    if ! cd "$dir" 2>/dev/null; then
      echo "${cfg.command}: $dir must exist on this host at the same path as on the server" >&2
      exit 1
    fi

    # OpenCode 2's TUI (OpenTUI) reads images from the Wayland clipboard by dlopen()ing
    # libwayland-client.so.0. NixOS has no global library path, so without this, image paste fails
    # (text paste through the terminal still works). Only the client process gets this; the agent's
    # tools run on the server.
    export LD_LIBRARY_PATH="${getLib pkgs.wayland}/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

    exec ${attachLoop} "''${url%/}/api/info" -- ${cfg.package}/bin/opencode --server "$url" "''${args[@]}"
  '';
in {
  options.fmf.apps.opencode-remote = with types; {
    enable = mkEnableOption "wrapper that connects the OpenCode TUI to a remote opencode-server";

    package = mkOption {
      type = package;
      default = pkgs.llm-agents.opencode;
      defaultText = literalExpression "pkgs.llm-agents.opencode";
      description = "OpenCode package. Keep it equal to the server's version.";
    };

    user = mkOption {
      type = strMatching "[a-z_][a-zA-Z0-9_-]*";
      default = config.fmf.user.name;
      defaultText = literalExpression "config.fmf.user.name";
      description = "User whose runtime secret directory holds the password. Must already exist.";
    };

    command = mkOpt (strMatching "[a-zA-Z0-9_-]+") "opencode-remote" "Name of the installed wrapper command (it does not shadow `opencode`).";

    url = mkOpt str "http://10.8.0.26:4096" "Server URL (vm-agent). The OPENCODE_REMOTE_URL environment variable overrides it per invocation.";

    username = mkOpt str "opencode" "HTTP basic auth user name for the health probe; must match the server (always `opencode` in OpenCode 2).";

    rootDir = mkOpt str "/home/${cfg.user}/code" "Directory to open when the caller gives no --dir. OpenCode 2 sends the client's working directory, so it must exist at the same path here and on the server.";

    followCwd = mkBoolOpt false ''
      If the current directory is inside rootDir, open that directory instead. Only enable on
      hosts that see the same tree at the same path as the server (a shared mount).
    '';

    passwordFile =
      mkOpt str "/var/lib/vault/users/${cfg.user}/opencode_server_password"
      "Runtime user-readable password file written by fmf.services.identity.user-secrets; keep the default.";
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = hasAttr cfg.user config.users.users;
        message = "fmf.apps.opencode-remote: user ${cfg.user} must already exist.";
      }
      {
        assertion = config.fmf.services.identity.vault-agent.enable;
        message = "fmf.apps.opencode-remote requires fmf.services.identity.vault-agent.enable (the password comes from user-secrets).";
      }
    ];

    environment.systemPackages = [wrapper];

    # The established per-user secret path: the same Vault KV and AppRole policy this host
    # already uses for its other user secrets (secret/campground/users/<user>, key below).
    fmf.services.identity.user-secrets = {
      enable = true;
      users.${cfg.user}.files = ["opencode_server_password"];
    };
  };
}
