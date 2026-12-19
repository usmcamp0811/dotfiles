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
    # Flake checks (attributes of checks.<system>) to build. null: build whichever of vault-access and
    # fleet the flake defines, found at push time (one extra evaluation of the flake's checks; a repo
    # without them gets a hook that does nothing). A list: build exactly these, with no lookup. Faster;
    # use it when you know your checks.
    checks ? null,
    # Python regex (pre-commit/prek `files`). The hook runs only when the pushed commits change a
    # matching path. The default is broad because fmf cannot know a downstream layout: any Nix or HCL
    # file and the input pins. Pass a narrower one that lists only what feeds the host configs.
    files ? ''(\.nix|\.hcl|(^|/)flake\.lock|^\.tack/pins\.(toml|lock\.json))$'',
  }: let
    system = pkgs.stdenv.hostPlatform.system;
    detect = checks == null;
    names =
      if detect
      then ["vault-access" "fleet"]
      else checks;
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
        # --no-write-lock-file: the hook must not change the checkout (prek fails a hook that does).
        flake="git+file://$repo?rev=$rev"

        names=(${lib.escapeShellArgs names})
        if ${lib.boolToString detect}; then
          defined="$(nix eval --no-write-lock-file --raw "$flake#checks.${system}" \
            --apply 'c: builtins.concatStringsSep " " (builtins.attrNames c)')"
          found=()
          for check in "''${names[@]}"; do
            if [[ " $defined " == *" $check "* ]]; then
              found+=("$check")
            fi
          done
          if [ "''${#found[@]}" -eq 0 ]; then
            echo "generated-files: this flake defines none of: ''${names[*]}; nothing to check"
            exit 0
          fi
          names=("''${found[@]}")
        fi
        targets=()
        for check in "''${names[@]}"; do
          targets+=("$flake#checks.${system}.$check")
        done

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
        name = "generated files are up to date (${toString names})";
        entry = lib.getExe generatedFilesCheck;
        stages = ["pre-push"];
        # Only when the push changes a matching file; then once for the whole flake, not per file.
        inherit files;
        pass_filenames = false;
        require_serial = true;
      };
    };
}
