{pkgs, ...}: let
  fake = pkgs.writeShellScriptBin "claude" ''
    set -eu
    [[ ! -v OPENCODE_PASSWORD && ! -v OPENCODE_SERVER_PASSWORD && ! -v OTHER_PROVIDER_KEY ]]
    if [[ "$*" == "auth status --json" ]]; then
      printf '{"loggedIn":true,"authMethod":"%s","apiProvider":"%s","email":"DO-NOT-LOG"}\n' \
        "''${AUTH_METHOD:-claude.ai}" "''${API_PROVIDER:-firstParty}"
    else
      [[ "$(umask)" == 0077 ]]
      printf '%s\n' "$@"
    fi
  '';
  claude = import ../../modules/nixos/services/ai/opencode-server/claude-agent.nix {
    inherit pkgs;
    package = fake;
    stateDir = "/";
    credentialVars = ["OTHER_PROVIDER_KEY"];
  };
in
  pkgs.runCommand "opencode-claude-agent" {} ''
    set -eu
    export CLAUDE_CONFIG_DIR=/
    export OPENCODE_PASSWORD=unused OPENCODE_SERVER_PASSWORD=unused OTHER_PROVIDER_KEY=unused
    claude=${claude}/bin/claude
    "$claude" --model 'test model' > output
    printf '%s\n' --model 'test model' | diff -u - output

    reject() {
      if "$@" --model test > output 2>&1; then
        echo "Claude accepted an unexpected account or override" >&2
        exit 1
      fi
      if grep -qE 'DO-NOT-LOG|test-secret' output; then
        echo "Claude launcher leaked status or an environment value" >&2
        exit 1
      fi
    }
    reject env AUTH_METHOD=api_key "$claude"
    grep -q 'needs a Claude subscription login' output
    reject env AUTH_METHOD=none "$claude"
    reject env API_PROVIDER=bedrock "$claude"
    reject env ANTHROPIC_API_KEY=test-secret "$claude"
    grep -q 'only the stored subscription login is allowed' output
    reject env ANTHROPIC_BASE_URL=test-secret "$claude"
    reject env CLAUDE_CODE_USE_BEDROCK=1 "$claude"
    reject env CLAUDE_CODE_OAUTH_TOKEN=test-secret "$claude"
    reject env CLAUDE_CONFIG_DIR=/tmp "$claude"
    grep -q 'remove configDir overrides' output

    touch "$out"
  ''
