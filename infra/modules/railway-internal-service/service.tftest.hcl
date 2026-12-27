mock_provider "railway" {
  mock_resource "railway_service" {
    defaults = { id = "12345678-1234-4234-8234-123456789014" }
  }
}
mock_provider "graphql" {}

variables {
  project_id     = "12345678-1234-4234-8234-123456789012"
  environment_id = "12345678-1234-4234-8234-123456789013"
  region         = "us-east4"
  image          = "ghcr.io/example/sidecar:1.2.3"
  variables      = { PORT = "4848", UPSTREAM_DB = "test-credential" }
  service = {
    id          = "sidecar"
    internal    = true
    port        = 4848
    health_path = "/keepalive"
    railway = {
      sleep                  = false
      replicas               = 1
      volume                 = { name = "sidecar-data", mount_path = "/data" }
      health_timeout_seconds = 600
    }
  }
}

run "private_service" {
  command = plan
  assert {
    condition     = railway_service.this.source_image == "ghcr.io/example/sidecar:1.2.3" && railway_service.this.volume.mount_path == "/data"
    error_message = "The image and the volume must be owned by OpenTofu."
  }
  assert {
    condition     = graphql_mutation.settings.mutation_variables.healthcheckPath == "/keepalive" && graphql_mutation.settings.mutation_variables.healthcheckTimeout == "600" && graphql_mutation.settings.mutation_variables.sleepApplication == "false"
    error_message = "An internal service keeps its deploy probe, time budget and sleep setting."
  }
}

run "same_settings_as_public_services" {
  command = plan
  assert {
    condition = (
      railway_service.this.name == "sidecar" &&
      replace(
        regex("(?s)  update_settings = .*?  lifecycle \\{", file("./main.tf")),
        "railway_service.this.id", "var.service_id"
      ) == regex("(?s)  update_settings = .*?  lifecycle \\{", file("../../release/rollout/main.tf"))
    )
    error_message = "Private and public services must use the same settings, reads and reset operation."
  }
  assert {
    condition = (
      railway_variable_collection.this.service_id == railway_service.this.id &&
      railway_variable_collection.this.environment_id == var.environment_id &&
      regex("(?s)resource \"railway_variable_collection\" .*?\\n\\}", file("./main.tf")) ==
      regex("(?s)resource \"railway_variable_collection\" .*?\\n\\}", file("../railway-service/main.tf"))
    )
    error_message = "Both operator modules must bind variables to the same service and environment inputs."
  }
  assert {
    condition = (
      graphql_mutation.image.mutation_variables.serviceId == railway_service.this.id &&
      graphql_mutation.image.mutation_variables.image == var.image &&
      graphql_mutation.regions.mutation_variables.environmentId == var.environment_id &&
      graphql_mutation.regions.mutation_variables.serviceId == railway_service.this.id
    )
    error_message = "Private image and region operations must stay attached to this service."
  }
}

run "rejects_hostname" {
  command = plan
  variables {
    service = {
      id       = "sidecar"
      internal = true
      hostname = "sidecar.example.com"
      port     = 4848
    }
  }
  expect_failures = [railway_service.this]
}

run "volume_rejects_multiple_writers" {
  command = plan
  variables {
    service = {
      id       = "sidecar"
      internal = true
      port     = 4848
      railway = {
        replicas = 2
        volume   = { name = "sidecar-data", mount_path = "/data" }
      }
    }
  }
  expect_failures = [railway_service.this]
}
