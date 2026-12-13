{
  pkgs,
  package,
  stateDir,
  credentialVars,
}:
pkgs.writeShellScriptBin "claude" ''
  set -euo pipefail
  umask 077

  # OpenCode merges project/provider connection settings into the Claude child environment.
  # Refuse alternate credentials or endpoints here, without affecting other OpenCode providers.
  if [[ "''${CLAUDE_CONFIG_DIR:-}" != ${pkgs.lib.escapeShellArg stateDir} ]]; then
    echo "opencode-server: Claude Agent must use the service's CLAUDE_CONFIG_DIR; remove configDir overrides." >&2
    exit 1
  fi
  for name in "''${!ANTHROPIC_@}" "''${!CLAUDE_CODE_USE_@}" "''${!CLAUDE_CODE_OAUTH_@}" \
    CLAUDE_CODE_EXTRA_BODY CLAUDE_CODE_PROVIDER_MANAGED_BY_HOST AWS_BEARER_TOKEN_BEDROCK; do
    if [[ -v "$name" ]]; then
      echo "opencode-server: remove Claude Agent API, cloud, or gateway overrides ($name); only the stored subscription login is allowed." >&2
      exit 1
    fi
  done
  unset -v OPENCODE_PASSWORD OPENCODE_SERVER_PASSWORD ${pkgs.lib.escapeShellArgs credentialVars}

  # Query the supported CLI, not the credential file. Do not show account details or raw errors.
  # Run outside the project so the status check does not load project settings.
  if ! (
    cd -- "$CLAUDE_CONFIG_DIR"
    ${pkgs.lib.getExe package} auth status --json
  ) 2>/dev/null | ${pkgs.jq}/bin/jq -e '.loggedIn == true and .authMethod == "claude.ai" and .apiProvider == "firstParty"' >/dev/null 2>&1; then
    echo "opencode-server: Claude Agent needs a Claude subscription login. Run claude auth login --claudeai as the service user with its CLAUDE_CONFIG_DIR." >&2
    exit 1
  fi

  exec ${pkgs.lib.getExe package} "$@"
''
