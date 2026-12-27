# Compare an independently verified set of records to a transfer plan.
# The deployment plan may only forget those records. The operator plan
# may only import them without changing them.
def records:
  $routes[0] | to_entries[] | .key as $service | .value as $r |
  (["traffic", "CNAME", $r.hostname, $r.target, $r.traffic_id],
   ["verification", "TXT", ("_railway-verify." + $r.hostname), $r.verification, $r.verification_id]) |
  .[0] as $kind |
  {address: (if $phase == "release" then "module.service[\($service|tojson)].cloudflare_dns_record.\($kind)"
             else "cloudflare_dns_record.\($kind)[\($service|tojson)]" end),
   zone_id: $r.zone_id, type: .[1], name: .[2], content: .[3], id: .[4], ttl: 1, proxied: false};

def observed:
  .resource_changes[] |
  if $phase == "release" then select(.change.actions == ["forget"]) else . end |
  .address as $address |
  (if $phase == "release" then .change.before else .change.after end) |
  {address: $address, zone_id, type, name, content, id, ttl, proxied};

. as $plan |
.format_version == "1.2" and .errored == false and
(.resource_changes | type == "array") and
($routes | length == 1) and ($routes[0] | type == "object" and length > 0) and
all(.checks[]?; .status == "pass") and
([records] | sort_by(.address)) == ([observed] | sort_by(.address)) and
all(.resource_changes[];
  .mode == "managed" and .previous_address == null and
  if $phase == "release" then
    .change.importing == null and
    (.change.actions == ["no-op"] or
     (.change.actions == ["forget"] and .type == "cloudflare_dns_record" and .change.after == null))
  else
    $phase == "adopt" and .type == "cloudflare_dns_record" and
    .change.actions == ["no-op"] and
    .change.importing.id == (.change.after.zone_id + "/" + .change.after.id)
  end) and
all(.output_changes[]?; .actions == ["no-op"]) and
all(.resource_drift[]?;
  $phase == "release" and .change.actions == ["update"] and
  (.change.before as $before | .change.after as $after |
  if .type == "railway_service" then
    .address as $addr |
    ($before + {source_image: $after.source_image}) == $after and
    any($plan.resource_changes[];
      .address == ($addr | sub("railway_service[.]this$"; "graphql_mutation.image")) and
      .change.after.mutation_variables.image == $after.source_image)
  elif .type == "graphql_mutation" and (.address | endswith(".graphql_mutation.settings")) then
    $before.query_response_input_key_map as $old |
    $after.query_response_input_key_map as $new |
    ($before + {query_response_input_key_map: $new}) == $after and
    ($old | keys) == ($new | keys) and
    all($old | keys[];
      . as $key | $old[$key] == $new[$key] or
      ((["healthcheckTimeout", "drainingSeconds", "startCommand"] | index($key)) != null and
       $after.mutation_variables[$key] == "null"))
  else false end))
