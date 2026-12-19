{
  lib,
  inputs,
  ...
}: {
  # Git hooks for a downstream flake, through git-hooks.nix (pinned here as `pre-commit-hooks`).
  #
  # The pre-push hook `generated-files` builds the downstream flake's drift checks for the commit being
  # pushed, and blocks the push when one fails. Those checks compare committed generated files with
  # what the host configs imply (Campground: `checks/vault-access` -> vault-access, `checks/fleet` -> fleet).
  # A check that the downstream flake does not define is skipped, so a repo without Vault or fleet
  # files gets a hook that does nothing.
  #
  # Use it in the downstream flake's default devShell; entering the shell (`nix develop`, or direnv
  # with `use flake`) installs the hooks into the clone:
  #
  #   hooks = inputs.fmf.lib.mkGitHooks {inherit pkgs; src = inputs.self;};
  #   mkShell { packages = hooks.enabledPackages; shellHook = hooks.shellHook; }
  #
  # Returns the git-hooks.nix `run` result (`shellHook`, `enabledPackages`, `config`).
  # Docs: docs/VAULT-APPROLES.md ("Pre-push hook").
  mkGitHooks = {
    pkgs,
    src,
    # flake checks (attributes of checks.<system>) that guard committed generated files
    checks ? ["vault-access" "fleet"],
    # Python regex (pre-commit/prek `files`). The hook runs only when the pushed commits change a
    # matching path. The checks evaluate host configs, so: any Nix file, the input pins (tack, or a
    # flake.lock), and the generated policy files themselves. A docs-only push skips the hook.
    files ? ''(\.nix|\.hcl|(^|/)flake\.lock|^\.tack/pins\.(toml|lock\.json))$'',
  }: let
    system = pkgs.stdenv.hostPlatform.system;
    generatedFilesCheck = pkgs.writeShellApplication {
      name = "check-generated-files";
      # `nix` is not listed on purpose: use the caller's nix, which matches their daemon and settings.
      runtimeInputs = [pkgs.git];
      text = ''
        # pre-commit sets PRE_COMMIT_TO_REF to the commit being pushed. Fall back to HEAD for a manual
        # `pre-commit run --hook-stage pre-push`.
        rev="''${PRE_COMMIT_TO_REF:-$(git rev-parse HEAD)}"
        repo="$(git rev-parse --show-toplevel)"
        # The pushed commit, not the working tree: uncommitted edits neither hide nor cause a failure.
        flake="git+file://$repo?rev=$rev"
        # --no-write-lock-file: the hook must not change the checkout (prek fails a hook that does).

        defined="$(nix eval --no-write-lock-file --raw "$flake#checks.${system}" \
          --apply 'c: builtins.concatStringsSep " " (builtins.attrNames c)')"
        targets=()
        names=()
        for check in ${lib.escapeShellArgs checks}; do
          if [[ " $defined " == *" $check "* ]]; then
            targets+=("$flake#checks.${system}.$check")
            names+=("$check")
          fi
        done
        if [ "''${#targets[@]}" -eq 0 ]; then
          echo "generated-files: this flake defines none of: ${toString checks}; nothing to check"
          exit 0
        fi

        echo "generated-files: building ''${names[*]} for ''${rev:0:12} (evaluates every host; a minute or more)"
        if ! nix build --no-write-lock-file --no-link --print-build-logs "''${targets[@]}"; then
          cat >&2 <<EOF

        generated-files: push BLOCKED. Committed generated files in ''${rev:0:12} are stale.
        The output above names them. From the repo root, run the generator for the failed check,
        commit the result and push again:

          nix run --inputs-from . fmf#vault-access   # check vault-access
          nix run --inputs-from . fmf#fleet          # check fleet

        Skip once (emergency only): git push --no-verify
        EOF
          exit 1
        fi
      '';
    };
  in
    inputs.pre-commit-hooks.lib.${system}.run {
      inherit src;
      hooks.generated-files = {
        enable = true;
        name = "generated files are up to date (${toString checks})";
        entry = lib.getExe generatedFilesCheck;
        stages = ["pre-push"];
        # Only when the push changes a matching file; then once for the whole flake, not per file.
        inherit files;
        pass_filenames = false;
        require_serial = true;
      };
    };
}
