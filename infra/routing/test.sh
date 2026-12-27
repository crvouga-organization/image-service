#!/usr/bin/env bash
# No provider calls or secrets. Exercise both sides of the transfer and
# check the release verifier against simulated public DNS answers.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if grep -Eiq 'CLOUDFLARE_API_TOKEN|ZONE_IDS|PRIMARY_ZONE' .github/workflows/deploy.yml; then
  echo 'DNS provider credentials and zone settings belong to the operator.' >&2
  exit 1
fi
echo '{"web":{"zone_id":"zone","hostname":"web.example.com","traffic_id":"one","target":"web.up.railway.app","verification_id":"two","verification":"proof"}}' > "$tmp/routes.json"
make_plan() {
  jq -nc --arg phase "$1" '
    def record($kind; $type; $id; $name; $content):
      {zone_id:"zone", name:$name, id:$id, type:$type, content:$content, ttl:1, proxied:false} as $r |
      {type:"cloudflare_dns_record", mode:"managed"} +
      if $phase == "adopt" then
        {address:"cloudflare_dns_record.\($kind)[\"web\"]",change:{actions:["no-op"],after:$r,importing:{id:("zone/" + $id)}}}
      else
        {address:"module.service[\"web\"].cloudflare_dns_record.\($kind)",change:{actions:["forget"],before:$r}}
      end;
    {format_version:"1.2", errored:false, resource_changes:[
      record("traffic";"CNAME";"one";"web.example.com";"web.up.railway.app"),
      record("verification";"TXT";"two";"_railway-verify.web.example.com";"proof")
    ]}'
}
for phase in release adopt; do
  plan=$(make_plan "$phase")
  review() {
    jq -e --arg phase "$phase" --slurpfile routes "$tmp/routes.json" -f infra/routing/review.jq >/dev/null
  }
  review <<<"$plan"
  edits=('.errored=true' '.checks=[{status:"unknown"}]' '.resource_changes += [.resource_changes[0]]'
    'del(.resource_changes[1])' '.resource_changes[0].change.actions=["delete"]'
    '.resource_changes[0].change.actions=["update"]' '.resource_changes[0].previous_address="other"'
    '.resource_changes[0].address="other"' '.resource_drift=[{type:"cloudflare_dns_record",change:{actions:["update"]}}]'
    '.output_changes.public.actions=["create"]')
  if [[ $phase == adopt ]]; then
    edits+=('.resource_changes[0].change.importing.id="wrong"' '.resource_changes[0].change.after.proxied=true')
  else
    plan=$(jq '.resource_changes += [{mode:"managed",address:"module.service.graphql_mutation.image",change:{actions:["no-op"],after:{mutation_variables:{image:"new"}}}}] |
      .resource_drift = [{type:"railway_service",address:"module.service.railway_service.this",change:{actions:["update"],before:{source_image:"old"},after:{source_image:"new"}}},
        {type:"graphql_mutation",address:"module.service.graphql_mutation.settings",change:{actions:["update"],
          before:{query_response_input_key_map:{startCommand:"old"},mutation_variables:{startCommand:"null"}},
          after:{query_response_input_key_map:{startCommand:"new"},mutation_variables:{startCommand:"null"}}}}]' <<<"$plan")
    review <<<"$plan"
    edits+=('.resource_drift[0].change.after.source_image="unexpected"' '.resource_drift[1].change.after.mutation_variables.startCommand="run"')
    edits+=('.resource_changes[0].change.before.id="wrong"' '.resource_changes[1].change.before.content="other"')
  fi
  for edit in "${edits[@]}"; do
    if jq "$edit" <<<"$plan" | review; then echo "Bad $phase allowed $edit" >&2; exit 1; fi
  done
done

# Use a shell function in a subshell to keep DNS lookups offline.
script=$PWD/scripts/check-dns.sh
cd "$tmp"
echo '{"services":{"web":{"hostname":"web.example.com"}}}' > hosting.json
dig() {
  case "${*: -2}" in
    'web.example.com. CNAME') echo web.up.railway.app. ;;
    '_railway-verify.web.example.com. TXT') echo '"proof"' ;;
    *) return 1 ;;
  esac
}
sleep() { :; }
export -f dig sleep
binding='{"domain":"web.example.com","status":{"verified":true,"verificationDnsHost":"_railway-verify.web","verificationToken":"proof","dnsRecords":[{"recordType":"DNS_RECORD_TYPE_CNAME","purpose":"DNS_RECORD_PURPOSE_TRAFFIC_ROUTE","requiredValue":"web.up.railway.app"}]}}'
plan_binding() {
  jq -cn --argjson binding "$1" '
    {data:{serviceInstance:{domains:{customDomains:[$binding]}}}} as $response |
    {prior_state:{values:{root_module:{resources:[
      {mode:"data",address:"data.graphql_query.binding",values:{query_response:($response|tojson)}}]}}}}'
}
plan_binding "$binding" | bash "$script"
for edit in '.status.verified=false' '.domain="wrong.example.com"' '.status.dnsRecords=[]' \
  '.status.dnsRecords += .status.dnsRecords' '.status.dnsRecords[0].requiredValue="other.up.railway.app"' \
  '.status.verificationDnsHost="_railway-verify.other"' '.status.verificationToken="bad"'; do
  if plan_binding "$(jq -c "$edit" <<<"$binding")" | bash "$script" 2>/dev/null; then echo "Bad binding accepted $edit" >&2; exit 1; fi
done
if plan_binding "$binding" | jq 'del(.prior_state.values.root_module.resources[])' | bash "$script" 2>/dev/null; then exit 1; fi
echo 'DNS transfer and public verification tests passed.'
