# Operator only. Deployment jobs have no access to this local state.
terraform {
  required_version = "~> 1.13.0"
  required_providers {
    github = { source = "integrations/github", version = "= 6.13.0" }
  }
  backend "local" {}
  encryption {
    key_provider "pbkdf2" "operator" { passphrase = var.operator_key }
    method "aes_gcm" "operator" { keys = key_provider.pbkdf2.operator }
    state {
      method   = method.aes_gcm.operator
      enforced = true
    }
    plan {
      method   = method.aes_gcm.operator
      enforced = true
    }
  }
}

variable "operator_key" {
  type      = string
  sensitive = true
  nullable  = false
  validation {
    condition     = length(trimspace(var.operator_key)) >= 32
    error_message = "Provide an independent operator passphrase."
  }
}

variable "credential" {
  type = object({
    token          = string
    token_id       = string
    project_id     = string
    environment_id = string
    service_id     = string
    domain_id      = string
  })
  sensitive = true
  nullable  = false
  validation {
    condition     = length(trimspace(var.credential.token)) > 0 && alltrue([for key, id in var.credential : can(regex("^[0-9a-f-]{36}$", id)) if key != "token"])
    error_message = "Provide the verified project credential and all binding IDs."
  }
}

provider "github" { owner = "crvouga-organization" }

resource "github_actions_secret" "release" {
  repository  = "image-service"
  secret_name = "RAILWAY_RELEASE"
  value       = jsonencode(var.credential)
  lifecycle { prevent_destroy = true }
}
