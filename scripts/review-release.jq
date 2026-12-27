# Inspect the saved plan in memory. Never log resource values or user inputs.
def allowed:
  (.address | type == "string" and length > 0) and
  .previous_address == null and .change.importing == null and
  (.change.actions as $actions |
    if .mode == "managed" then
      $actions == ["no-op"] or $actions == ["create"] or $actions == ["update"]
    elif .mode == "data" then
      $actions == ["read"] or $actions == ["no-op"]
    else false end);

.format_version == "1.2" and .errored == false and
(.resource_changes | type == "array" and length > 0) and
any(.resource_changes[]; .mode == "managed") and
all(.resource_changes[]; allowed) and
all(.resource_drift[]?; allowed) and
all(.checks[]?; .status == "pass" or .status == "unknown") and
# Key rotation can roll the existing image and settings forward.
([.resource_changes[] | select(.mode == "managed") | .address] | sort) == ([
  "module.service[\"image-service\"].cloudflare_dns_record.traffic",
  "module.service[\"image-service\"].cloudflare_dns_record.verification",
  "module.service[\"image-service\"].graphql_mutation.image",
  "module.service[\"image-service\"].graphql_mutation.regions",
  "module.service[\"image-service\"].graphql_mutation.settings",
  "module.service[\"image-service\"].railway_custom_domain.this",
  "module.service[\"image-service\"].railway_service.this",
  "module.service[\"image-service\"].railway_variable_collection.this",
  "railway_project.this"
] | sort) and
all(.resource_changes[] | select(.mode == "managed");
    .change.actions == ["no-op"] or
    (.change.actions == ["update"] and
     (.address as $address | [
  "module.service[\"image-service\"].graphql_mutation.image",
  "module.service[\"image-service\"].graphql_mutation.settings"
] | index($address) != null)))
