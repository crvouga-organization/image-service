mock_provider "railway" {
  mock_resource "railway_project" {
    defaults = {
      id                  = "12345678-1234-4234-8234-123456789012"
      default_environment = { id = "12345678-1234-4234-8234-123456789013", name = "production" }
    }
  }
  mock_resource "railway_service" {
    defaults = { id = "12345678-1234-4234-8234-123456789014" }
  }
  mock_resource "railway_custom_domain" {
    defaults = {
      dns_record_value          = "service.up.railway.app"
      verification_host_label   = "_railway-verify.app.example.com"
      verification_record_value = "verification-value"
    }
  }
}
mock_provider "graphql" {}
mock_provider "cloudflare" {
  mock_data "cloudflare_zone" {
    defaults = { id = "zone-other" }
  }
  mock_data "cloudflare_api_token_permission_groups_list" {
    defaults = { result = [{ id = "group-id", name = "Workers R2 Storage Bucket Item Write", scopes = [] }] }
  }
}
variables {
  state_passphrase      = "test-only-passphrase-of-at-least-32-characters"
  repository            = "owner/app"
  image_tag             = "revision"
  railway_token         = "railway-token"
  cloudflare_api_token  = "cloudflare-token"
  cloudflare_account_id = "account"
  project_name          = "app"
  image_owner           = "owner"
  image_prefix          = "app"
  bucket_name           = "app-bucket"
  zones                 = { "example.com" = "zone-primary" }
  primary_zone          = "example.com"
  app_secrets           = { SESSION_SECRET = "session" }
  manifest = {
    services = {
      web = {
        build       = { dockerfile = "./Dockerfile", context = "." }
        hostname    = "web.example.com"
        aliases     = [{ hostname = "www.example.app", zone = "example.app", proxied = true }]
        port        = 8080
        health_path = "/health"
        railway     = { sleep = false }
        env         = { PORT = 8080, MODE = "production" }
        secrets     = ["SESSION_SECRET"]
      }
      sidecar = {
        image = "ghcr.io/vendor/sidecar:1.0.0"
        port  = 4848
      }
    }
  }
}

run "hosts_the_manifest_with_own_resources" {
  command = plan
  assert {
    condition     = module.service["web"].id != null && length(module.service) == 1 && length(module.internal_service) == 1
    error_message = "Services with a hostname are public; the others are internal."
  }
  assert {
    condition     = local.images["web"] == "docker.io/owner/app-web:revision" && local.images["sidecar"] == "ghcr.io/vendor/sidecar:1.0.0"
    error_message = "Built services use this repository's registry and run revision; others keep their image."
  }
  assert {
    condition     = nonsensitive(local.variables["web"]).S3_BUCKET == "app-bucket" && nonsensitive(local.variables["web"]).SESSION_SECRET == "session"
    error_message = "Variables combine env, this repository's secrets and its own storage."
  }
  assert {
    condition     = !contains(keys(nonsensitive(local.variables["web"])), "DATABASE_URL")
    error_message = "This service needs no database credentials."
  }
  assert {
    condition     = !contains(keys(nonsensitive(local.variables["web"])), "OTEL_EXPORTER_OTLP_ENDPOINT")
    error_message = "No OTEL injection when otel is null."
  }
  assert {
    condition     = cloudflare_dns_record.alias["www.example.app"].zone_id == "zone-other" && cloudflare_dns_record.alias["www.example.app"].proxied
    error_message = "Aliases resolve existing application-owned zones."
  }
  assert {
    condition     = length(cloudflare_r2_bucket.app) == 1
    error_message = "A bucket is created only when declared."
  }
}

run "rejects_ambiguous_services" {
  command = plan
  variables {
    manifest = { services = { web = { image = "x", build = { dockerfile = "Dockerfile" }, port = 80 } } }
  }
  expect_failures = [var.manifest]
}

run "release_without_dns_access" {
  command = plan
  variables {
    cloudflare_api_token = null
    bucket_name          = ""
    zones                = {}
    primary_zone         = ""
    manifest             = { services = { web = { image = "x", port = 80, hostname = "app.example.com", env = { PORT = "80" } } } }
  }
  assert {
    condition     = output.services["web"].hostname == "app.example.com" && length(module.service) == 1
    error_message = "Public releases keep the Railway domain without any DNS credentials."
  }
}

run "rejects_unmanaged_storage" {
  command = plan
  variables {
    cloudflare_api_token = null
    manifest             = { services = { web = { image = "x", port = 80 } } }
  }
  expect_failures = [var.cloudflare_api_token]
}

run "rejects_unmanaged_alias" {
  command = plan
  variables {
    cloudflare_api_token = null
    bucket_name          = ""
    manifest             = { services = { web = { image = "x", port = 80, hostname = "app.example.com", env = { PORT = "80" }, aliases = [{ hostname = "www.example.com", zone = "example.com" }] } } }
  }
  expect_failures = [var.cloudflare_api_token]
}

run "rejects_unknown_fields" {
  command = plan
  variables {
    manifest = { services = { web = { image = "x", port = 80, platform = ["DATABASE_URL"] } } }
  }
  expect_failures = [var.manifest]
}
