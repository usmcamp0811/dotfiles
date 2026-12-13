{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.apps.paseo-remote;

  # The Paseo CLI selects a daemon from PASEO_HOST and authenticates with PASEO_PASSWORD
  # (packages/cli/src/utils/daemon-target.ts and client.ts upstream). Every argument passes through.
  wrapper = pkgs.writeShellScriptBin cfg.command ''
    set -eu

    password_file=${escapeShellArg cfg.passwordFile}
    if [ ! -r "$password_file" ]; then
      echo "${cfg.command}: cannot read $password_file" >&2
      echo "${cfg.command}: the Vault-rendered password is missing (check: systemctl status user-secrets-${cfg.user})" >&2
      exit 1
    fi
    PASEO_PASSWORD="$(< "$password_file")"
    PASEO_HOST="''${PASEO_REMOTE_HOST:-${cfg.host}}"
    export PASEO_PASSWORD PASEO_HOST
    # The CLI refuses to choose when both a local home and a remote host are set.
    unset PASEO_HOME

    exec ${cfg.package}/bin/paseo "$@"
  '';
in {
  options.fmf.apps.paseo-remote = with types; {
    enable = mkEnableOption "wrapper that connects the Paseo CLI to a remote paseo-server";

    package = mkOption {
      type = package;
      default = pkgs.llm-agents.paseo;
      defaultText = literalExpression "pkgs.llm-agents.paseo";
      description = "Paseo package for the CLI. Keep it equal to the server's version.";
    };

    user = mkOption {
      type = strMatching "[a-z_][a-zA-Z0-9_-]*";
      default = config.fmf.user.name;
      defaultText = literalExpression "config.fmf.user.name";
      description = "User whose runtime secret directory holds the password. Must already exist.";
    };

    command = mkOpt (strMatching "[a-zA-Z0-9_-]+") "paseo-remote" "Name of the installed wrapper command (it does not shadow `paseo`).";

    host = mkOption {
      type = str;
      example = "192.168.50.10:6767";
      description = "Daemon endpoint (`host:port`, or any Paseo host URI without a password). The PASEO_REMOTE_HOST environment variable overrides it per invocation.";
    };

    passwordFile =
      mkOpt str "/var/lib/vault/users/${cfg.user}/paseo_server_password"
      "Runtime user-readable password file written by fmf.services.identity.user-secrets; keep the default.";

    desktop = {
      enable = mkBoolOpt false "Install the Paseo desktop app. Enable on graphical hosts only; it pulls in Electron.";
      package = mkOption {
        type = package;
        default = pkgs.llm-agents.paseo-desktop;
        defaultText = literalExpression "pkgs.llm-agents.paseo-desktop";
        description = "Paseo desktop package. Keep it equal to the server's version.";
      };
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = hasAttr cfg.user config.users.users;
        message = "fmf.apps.paseo-remote: user ${cfg.user} must already exist.";
      }
      {
        assertion = config.fmf.services.identity.vault-agent.enable;
        message = "fmf.apps.paseo-remote requires fmf.services.identity.vault-agent.enable (the password comes from user-secrets).";
      }
      {
        assertion = !(hasInfix "password=" cfg.host);
        message = "fmf.apps.paseo-remote.host must not contain a password; it would be stored in the Nix store.";
      }
    ];

    environment.systemPackages = [wrapper] ++ optional cfg.desktop.enable cfg.desktop.package;

    # The established per-user secret path: the same Vault KV and AppRole policy this host
    # already uses for its other user secrets (secret/<mount>/users/<user>, key below).
    fmf.services.identity.user-secrets = {
      enable = true;
      users.${cfg.user}.files = ["paseo_server_password"];
    };
  };
}
