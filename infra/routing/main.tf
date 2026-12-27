# Only the project operator runs this root. The release job checks public
# answers against Railway and has no credentials for the DNS provider.
terraform {
  required_version = "~> 1.13.0"
  required_providers {
    cloudflare = { source = "cloudflare/cloudflare", version = "= 5.26.0" }
  }
  backend "local" {}
  encryption {
    key_provider "pbkdf2" "routing" { passphrase = var.routing_key }
    method "aes_gcm" "routing" { keys = key_provider.pbkdf2.routing }
    state {
      method   = method.aes_gcm.routing
      enforced = true
    }
    plan {
      method   = method.aes_gcm.routing
      enforced = true
    }
  }
}

provider "cloudflare" {}

variable "routing_key" {
  type      = string
  sensitive = true
  nullable  = false
  validation {
    condition     = length(trimspace(var.routing_key)) >= 32
    error_message = "Use an independent routing key of at least 32 characters."
  }
}

locals {
  manifest = jsondecode(file("${path.module}/../../hosting.json"))
  hosts    = { for name, s in local.manifest.services : name => s.hostname if try(s.hostname, null) != null }
}

variable "routes" {
  type = map(object({
    zone_id         = string
    hostname        = string
    traffic_id      = string
    target          = string
    verification_id = string
    verification    = string
  }))
  nullable = false
  validation {
    condition = (
      length(var.routes) > 0 && toset(keys(var.routes)) == toset(keys(local.hosts)) &&
      length(distinct(flatten([for r in var.routes : [r.traffic_id, r.verification_id]]))) == 2 * length(var.routes) &&
      alltrue([for name, r in var.routes : (
        r.hostname == lookup(local.hosts, name, "") &&
        can(regex("^[a-z0-9-]+[.]up[.]railway[.]app$", r.target)) &&
        length(trimspace(r.verification)) > 0 &&
        alltrue([for id in [r.zone_id, r.traffic_id, r.verification_id] : can(regex("^[a-f0-9]{32}$", id))])
      )])
    )
    error_message = "Match every public hostname and provide distinct original DNS IDs and verified Railway answers."
  }
}

import {
  for_each = var.routes
  to       = cloudflare_dns_record.traffic[each.key]
  id       = "${each.value.zone_id}/${each.value.traffic_id}"
}

resource "cloudflare_dns_record" "traffic" {
  for_each = var.routes
  zone_id  = each.value.zone_id
  name     = each.value.hostname
  type     = "CNAME"
  content  = each.value.target
  ttl      = 1
  proxied  = false
  lifecycle { prevent_destroy = true }
}

import {
  for_each = var.routes
  to       = cloudflare_dns_record.verification[each.key]
  id       = "${each.value.zone_id}/${each.value.verification_id}"
}

resource "cloudflare_dns_record" "verification" {
  for_each = var.routes
  zone_id  = each.value.zone_id
  name     = "_railway-verify.${each.value.hostname}"
  type     = "TXT"
  content  = each.value.verification
  ttl      = 1
  lifecycle { prevent_destroy = true }
}
