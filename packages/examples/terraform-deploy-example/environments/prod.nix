# Prod: remote S3 state, real registry. The bucket and registry names are
# placeholders; replace them before use. Requires AWS credentials for the
# state bucket and a prior `skopeo login` for the registry.
{
  backend = ''
    terraform {
      backend "s3" {
        bucket  = "example-terraform-state"
        key     = "terraform-deploy-example/prod.tfstate"
        region  = "us-east-1"
        encrypt = true
      }
    }
  '';

  initArgs = "";

  values = {
    environment = "prod";
    registry_repository = "registry.example.com/team/terraform-deploy-example";
    registry_tls_verify = true;
  };
}
