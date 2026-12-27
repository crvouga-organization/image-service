terraform {
  required_providers {
    railway    = { source = "terraform-community-providers/railway", version = "= 0.6.2" }
    cloudflare = { source = "cloudflare/cloudflare", version = "= 5.26.0" }
  }
}

variable "project_id" { type = string }
variable "environment_id" { type = string }
variable "service" { type = any }
variable "image" { type = string }
variable "region" { type = string }
variable "variables" {
  type      = map(string)
  sensitive = true
}

resource "railway_service" "this" {
  name         = var.service.id
  project_id   = var.project_id
  source_image = var.image
  regions      = [{ region = var.region, num_replicas = try(var.service.railway.replicas, 1) }]
  volume       = try(var.service.railway.volume, null)
  lifecycle {
    # The release root owns image changes. Railway reads a
    # volume back as null, so an imported service would otherwise plan a
    # replacement; a volume is set only when the service is created.
    # Railway 0.6.2 ignores replica updates. As for identity services,
    # set regions on creation. The release root tracks settings.
    ignore_changes  = [source_image, volume, regions]
    prevent_destroy = true
    precondition {
      condition     = try(var.service.railway.registry, null) == null
      error_message = "Deploy a public image without registry credentials."
    }
    precondition {
      condition     = try(var.service.railway.volume, null) == null || try(var.service.railway.replicas, 1) == 1
      error_message = "A volume-backed service must run exactly one replica."
    }
  }
}

resource "railway_variable_collection" "this" {
  service_id     = railway_service.this.id
  environment_id = var.environment_id
  variables      = [for name, value in var.variables : { name = name, value = value }]
}

resource "railway_custom_domain" "this" {
  domain         = var.service.hostname
  environment_id = var.environment_id
  service_id     = railway_service.this.id
  target_port    = var.service.port
}

# Transfer the existing records without changing DNS. Only the operator
# can apply this transition. Routine releases reject all state removals.
removed {
  from = cloudflare_dns_record.traffic
  lifecycle { destroy = false }
}

removed {
  from = cloudflare_dns_record.verification
  lifecycle { destroy = false }
}

output "id" { value = railway_service.this.id }
output "variable_names" { value = sort(nonsensitive(keys(var.variables))) }
