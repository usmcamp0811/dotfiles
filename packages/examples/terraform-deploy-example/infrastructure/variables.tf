# Every value comes from the environment's tfvars file, which Nix generates
# from environments/<env>.nix. Store paths (image archive, push script) are
# filled in by Nix, so they always point at the build that the wrapper uses.

variable "environment" {
  type        = string
  description = "Environment name, for example dev or prod."
}

variable "image_name" {
  type        = string
  description = "Image name. Used as the tag prefix."
}

variable "image_tar_path" {
  type        = string
  description = "Nix store path of the docker-archive image file."
}

variable "push_image_script_path" {
  type        = string
  description = "Nix store path of the push-image executable."
}

variable "registry_repository" {
  type        = string
  description = "Destination repository without a tag, for example registry.example.com/team/app."
}

variable "registry_tls_verify" {
  type        = bool
  description = "Verify the registry TLS certificate. Set to false only for a local test registry."
  default     = true
}
