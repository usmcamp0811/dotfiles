# Environment-independent infrastructure. The wrapper in ../default.nix copies
# this directory into a temporary run directory, adds the environment's
# backend.tf, and passes the environment's tfvars file with -var-file.
#
# The only "resource" here is the image push, so the dev environment needs no
# cloud provider or credentials. A real deployment would pass local.image_uri
# to a consumer such as aws_lambda_function.image_uri or a Kubernetes manifest.

locals {
  # Tag the image with a prefix of the archive's MD5 hash. A new Nix build
  # gives a new tag, so consumers of image_uri update only when the image
  # content changes.
  image_tag = "${var.image_name}-${substr(filemd5(var.image_tar_path), 0, 8)}"
  image_uri = "${var.registry_repository}:${local.image_tag}"
}

# Pushes the Nix-built image archive to the registry. Terraform replaces this
# resource (and runs the push again) when the archive or destination changes.
resource "terraform_data" "push_image" {
  triggers_replace = {
    image_tar_md5 = filemd5(var.image_tar_path)
    image_uri     = local.image_uri
  }

  provisioner "local-exec" {
    command = join(" ", [
      var.push_image_script_path,
      "--tar", var.image_tar_path,
      "--dest", local.image_uri,
      "--tls-verify", tostring(var.registry_tls_verify),
    ])
  }
}
