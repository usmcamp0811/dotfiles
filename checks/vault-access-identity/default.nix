# `vault-access` with identity.nix (human access: OIDC role, external groups, projects, personal secrets)
# against a throwaway Vault dev server inside the build sandbox. test.sh lists what it proves; a downstream
# repo can run the same script on its own declaration.
#
# Run: nix build .#checks.x86_64-linux.vault-access-identity
{pkgs, ...}:
pkgs.runCommand "vault-access-identity" {
  nativeBuildInputs = [pkgs.fmf.vault-access pkgs.vault-bin pkgs.git pkgs.jq pkgs.openssl pkgs.nix pkgs.getent];
} ''
  # evaluate plain files without a Nix daemon
  export NIX_REMOTE=dummy:// NIX_STATE_DIR=$TMPDIR/nix-state
  bash ${./test.sh} vault-access ${./fixture} admins users demo
  touch $out
''
