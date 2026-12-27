#!/usr/bin/env bash
# Only public Railway answers leave the JSON filter. Do not log the plan.
set -euo pipefail
check_answer() {
  local host=$1 kind=$2 expected=$3 actual
  for attempt in 1 2 3; do
    if actual=$(dig +short +time=5 +tries=1 "$host." "$kind") && [[ $actual == "$expected" ]]; then
      return 0
    fi
    if [[ $attempt != 3 ]]; then sleep 3; fi
  done
  echo "Unexpected $kind answer for $host" >&2
  return 1
}

records=$(jq -er --slurpfile manifest hosting.json '
  ([$manifest[0].services[] | .hostname // empty] | sort) as $hosts |
  [.resource_changes[] | select(.type == "railway_custom_domain") |
    select(.change.actions == ["no-op"]) | .change.after] as $domains |
  if ($hosts | length) > 0 and ($domains | map(.domain) | sort) == $hosts then
    $domains[] |
    .verification_host_label as $label |
    ("_railway-verify." + .domain) as $fqdn |
    select(($label | startswith("_railway-verify.")) and
      ($label == $fqdn or ($fqdn | startswith($label + "."))) and
      (.dns_record_value | test("^[a-z0-9-]+[.]up[.]railway[.]app$")) and
      (.verification_record_value | length > 0)) |
    [.domain, .dns_record_value, $fqdn, .verification_record_value] | @tsv
  else error("Missing or changed Railway binding") end')
test "$(wc -l <<<"$records")" -eq "$(jq '[.services[] | .hostname // empty] | length' hosting.json)"
while IFS=$'\t' read -r domain target label proof; do
  check_answer "$domain" CNAME "$target."
  check_answer "$label" TXT "\"$proof\""
done <<<"$records"
