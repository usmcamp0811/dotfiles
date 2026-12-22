# Dev: local state file, local test registry. Needs no cloud credentials.
{
  # Copied into the run directory as backend.tf.
  backend = ''
    terraform {
      backend "local" {}
    }
  '';

  # Extra `tofu init` arguments, evaluated by the shell at run time. The run
  # directory is temporary, so local state must live outside it.
  initArgs = ''-backend-config="path=''${XDG_STATE_HOME:-$HOME/.local/state}/terraform-deploy-example/dev.tfstate"'';

  # Environment-specific tfvars. default.nix adds the artifact paths.
  values = {
    environment = "dev";
    registry_repository = "localhost:5000/terraform-deploy-example";
    registry_tls_verify = false;
  };
}
