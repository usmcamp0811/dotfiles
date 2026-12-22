{
  lib,
  pkgs,
  ...
}:
# Minimal example of a Nix-wrapped Terraform deployment: Nix builds the image,
# generates per-environment tfvars that point at the image and push script by
# store path, and wraps OpenTofu so one command deploys one environment.
#
#   nix run .#terraform-deploy-example.dev -- plan
#
# See README.md for the layout and how to add an environment.
let
  # 1. The artifact. Terraform receives its store path through tfvars, so
  #    `nix run` builds the image before Terraform starts.
  image = pkgs.dockerTools.buildLayeredImage {
    name = "terraform-deploy-example";
    tag = "latest";
    contents = [pkgs.hello];
    config.Cmd = ["/bin/hello"];
  };

  # 2. The push tool. Terraform runs it from a local-exec provisioner.
  #    skopeo copies the archive straight to the registry, so no Docker
  #    daemon is required.
  skopeoPolicy = pkgs.writeText "policy.json" (builtins.toJSON {
    # Accept unsigned images. The archive is a local Nix build output.
    default = [{type = "insecureAcceptAnything";}];
  });
  push-image = pkgs.writeShellApplication {
    name = "push-image";
    runtimeInputs = [pkgs.skopeo];
    text = ''
      usage() {
        echo "usage: push-image --tar <docker-archive> --dest <registry/repo:tag> [--tls-verify true|false]" >&2
        exit 2
      }

      tar="" dest="" tls_verify="true"
      while [ "$#" -gt 0 ]; do
        case "$1" in
          --tar) tar="$2"; shift 2 ;;
          --dest) dest="$2"; shift 2 ;;
          --tls-verify) tls_verify="$2"; shift 2 ;;
          *) usage ;;
        esac
      done
      [ -n "$tar" ] && [ -n "$dest" ] || usage

      echo "Pushing $tar -> $dest"
      skopeo --policy ${skopeoPolicy} copy \
        --dest-tls-verify="$tls_verify" \
        "docker-archive:$tar" "docker://$dest"
    '';
  };

  # Values shared by every environment. Environment files add the rest.
  artifactValues = {
    image_name = "terraform-deploy-example";
    image_tar_path = "${image}";
    push_image_script_path = lib.getExe push-image;
  };

  # 3. The wrapper. Assembles infrastructure/ + backend.tf + tfvars in a
  #    temporary run directory, runs `tofu init`, then the caller's command.
  mkDeploy = envName: let
    env = import ./environments/${envName}.nix;

    # terraform.tfvars.json is loaded automatically by every command that
    # takes variables, so the wrapper never has to append -var-file.
    tfvars = pkgs.writeText "terraform.tfvars.json" (builtins.toJSON (artifactValues // env.values));

    terraformDir = pkgs.runCommand "terraform-deploy-example-${envName}" {} ''
      mkdir -p $out
      cp -r ${./infrastructure}/. $out/
      cp ${pkgs.writeText "backend.tf" env.backend} $out/backend.tf
      cp ${tfvars} $out/terraform.tfvars.json
    '';
  in
    pkgs.writeShellApplication {
      name = "terraform-deploy-example-${envName}";
      runtimeInputs = [pkgs.opentofu];
      text = ''
        work_dir="$(mktemp -d -t terraform-deploy-example-${envName}.XXXXXX)"
        trap 'rm -rf "$work_dir"' EXIT
        cp -r ${terraformDir}/. "$work_dir/"
        chmod -R u+w "$work_dir"
        cd "$work_dir"

        echo "Environment: ${envName}"
        echo "Configuration: ${terraformDir}"
        tofu init -input=false ${env.initArgs}
        tofu "$@"
      '';
      # Inspect the generated files without running Terraform:
      #   nix build .#terraform-deploy-example.dev.terraformDir
      passthru = {inherit tfvars terraformDir;};
    };

  help = pkgs.writeShellApplication {
    name = "terraform-deploy-example";
    text = ''
      cat <<'EOF'
      Usage: nix run .#terraform-deploy-example.<env> -- <tofu command> [args]

      Environments: dev, prod
      Examples:
        nix run .#terraform-deploy-example.dev -- plan
        nix run .#terraform-deploy-example.dev -- apply
        nix run .#terraform-deploy-example.dev -- output image_uri
      EOF
    '';
  };
in
  help
  // {
    dev = mkDeploy "dev";
    prod = mkDeploy "prod";
    inherit image push-image;
  }
