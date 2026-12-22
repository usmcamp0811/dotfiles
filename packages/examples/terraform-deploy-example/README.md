# terraform-deploy-example

A minimal Nix-wrapped Terraform deployment. One command builds a container
image, generates the environment's tfvars, and runs OpenTofu against a
temporary copy of the configuration:

```sh
nix run .#terraform-deploy-example.dev -- plan
```

Use this package as a reference when you wrap a Terraform deployment in Nix.
It shows the pattern only. The only resource it manages is an image push.

## How it works

| Step | Where | What happens |
| --- | --- | --- |
| 1. Build the artifact | `default.nix` (`image`) | `dockerTools.buildLayeredImage` builds a docker-archive file in the Nix store. |
| 2. Build the push tool | `default.nix` (`push-image`) | A `skopeo copy` script that pushes an archive to a registry without a Docker daemon. |
| 3. Generate tfvars | `default.nix` (`mkDeploy`) + `environments/<env>.nix` | Nix merges the shared artifact values with the environment `values` and writes `terraform.tfvars.json`. The image and push script appear as store paths. |
| 4. Assemble the configuration | `default.nix` (`terraformDir`) | Copies `infrastructure/`, writes the environment `backend` as `backend.tf`, and adds the tfvars. |
| 5. Run | `terraform-deploy-example-<env>` | Copies the configuration into a temporary directory, runs `tofu init` with the environment `initArgs`, then `tofu <your arguments>`. The directory is deleted on exit. |
| 6. Push | `infrastructure/main.tf` | `terraform_data.push_image` runs `push-image` from a `local-exec` provisioner. The tag is `<image_name>-<first 8 chars of the archive MD5>`, so the push repeats only when the image changes. |

Because the tfvars refer to store paths, Nix builds the image and push script
before Terraform starts. Terraform never builds anything.

### Files

```text
default.nix               image, push-image, mkDeploy wrapper, exported attributes
environments/dev.nix      local state, local test registry
environments/prod.nix     S3 state, real registry (placeholder names)
infrastructure/*.tf       environment-independent Terraform
```

### Exported attributes

| Attribute | Purpose |
| --- | --- |
| `.#terraform-deploy-example` | Prints usage. |
| `.#terraform-deploy-example.<env>` | Deployment wrapper for one environment. |
| `.#terraform-deploy-example.<env>.tfvars` | The generated `terraform.tfvars.json`. |
| `.#terraform-deploy-example.<env>.terraformDir` | The assembled configuration. |
| `.#terraform-deploy-example.image` | The image archive. |
| `.#terraform-deploy-example.push-image` | The push tool. |

## Usage

Run these commands from the dotfiles repository root.

Inspect what Terraform will receive, without running it:

```sh
nix build .#terraform-deploy-example.dev.terraformDir
ls result/
cat result/terraform.tfvars.json
```

Plan the dev environment. Dev needs no cloud credentials. Its state file is
`${XDG_STATE_HOME:-$HOME/.local/state}/terraform-deploy-example/dev.tfstate`.

```sh
nix run .#terraform-deploy-example.dev -- plan
```

Apply the dev environment. Apply pushes the image, so a registry must listen on
`localhost:5000` first:

```sh
podman run -d --rm --name registry -p 5000:5000 docker.io/library/registry:2
nix run .#terraform-deploy-example.dev -- apply
nix run .#terraform-deploy-example.dev -- output image_uri
```

Expected result: apply reports `1 added`, and `output image_uri` prints
`localhost:5000/terraform-deploy-example:terraform-deploy-example-<hash>`.

`apply` and `destroy` on `prod` change real state and push to a real registry.
Replace the placeholder bucket and registry in `environments/prod.nix` first.
Log in to the registry before you apply, for example for Amazon ECR:

```sh
aws ecr get-login-password | skopeo login --username AWS --password-stdin <ACCOUNT_ID>.dkr.ecr.<REGION>.amazonaws.com
```

## Add an environment

1. Copy `environments/dev.nix` to `environments/<env>.nix`.
2. Set `backend`, `initArgs`, and `values` for the new environment.
3. Add `<env> = mkDeploy "<env>";` to the attribute set at the end of `default.nix`.
4. Run `git add environments/<env>.nix`. Flake evaluation ignores untracked files.
5. Verify with `nix build .#terraform-deploy-example.<env>.terraformDir`.

To add a variable, declare it in `infrastructure/variables.tf`. Then set it in
`artifactValues` (if it is a build output) or in each environment's `values`.

## Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| `No value for required variable` | The variable is declared in `variables.tf` but missing from `artifactValues` and the environment `values`. |
| `pinging container registry localhost:5000: ... connection refused` | No local registry runs. Start one with the `podman run` command above. |
| `requested access to the resource is denied` / `unauthorized` | Registry login is missing or expired. Run `skopeo login` for the registry. |
| `Error: Backend initialization required` or S3 access errors on prod | The prod backend uses placeholder names or AWS credentials are missing. |
| New environment file not found during evaluation | The file is untracked. Run `git add`. |

## Relation to other repositories

This example reduces a larger production deployment wrapper to its core
pattern. Real deployments typically add the following on top of it:

- Providers bundled with `opentofu.withPlugins` (or `terraform.withPlugins`) so
  `init` downloads nothing. [`packages/scripts/ec2-build`](../../scripts/ec2-build/README.md)
  does this.
- An image consumer, for example `aws_lambda_function` with
  `package_type = "Image"` and `image_uri = local.image_uri`, plus a
  `depends_on` on `terraform_data.push_image`.
- Registry login inside the push tool, for example `aws ecr get-login-password`.

dotfiles uses OpenTofu. The `.tf` files also work with Terraform.
