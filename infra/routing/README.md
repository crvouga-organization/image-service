# Public DNS ownership

The project operator manages the existing CNAME and verification TXT records in this root. The operator manages the Railway domain binding in the parent root. The [release root](../release/README.md) reads the live binding with a project token. A normal deployment needs only its bucket credentials for Cloudflare. It checks both public answers against Railway before applying an image update. A missing record or changed binding stops the release.

## Routine check

Restore the latest encrypted operator state and routing inputs from backup. Supply a dedicated zone credential through `CLOUDFLARE_API_TOKEN`, a separate random `TF_VAR_routing_key` and the validated map as `TF_VAR_routes`. Keep state and plans outside the checkout. Run from this directory with OpenTofu 1.13.0 and tracing off.

```bash
set -euo pipefail
umask 077
tofu init -lockfile=readonly -backend-config="path=$PRIVATE/routing.tfstate"
tofu plan -input=false -parallelism=1 -detailed-exitcode -out="$PRIVATE/check.tfplan"
```

Expect exit code zero. Stop if the state is missing, a hostname changed, or the plan proposes a write. For a planned routing change, review both roots and the public answers before applying a new saved plan. Do not grant DNS access to the release job.

## Historical one-time transfer

1. Pause concurrent changes. Archive the encrypted application state and independently verify its lineage, serial, live record IDs, zone, TTL, content, proxy status and Railway binding. Keep the keys separate from the backups. Store the verified routes in a private JSON file keyed by service name with the fields in [main.tf](main.tf). Keep JSON plans out of logs.
2. With an empty routing state only for this first adoption, preview both imports. Require unchanged records. In the application root, plan with operator access and the **currently deployed** revision. Review every refresh difference. Require exactly the original records to leave application state without destruction. The release workflow rejects that transition.
3. Use the following check in the corresponding initialized root. Set `phase=release` for the application root or `phase=adopt` for the routing root. Set `guard` to the absolute path of [review.jq](review.jq). Compare with an independently verified routes file. Review the full list of unchanged application resources separately.

```bash
set -euo pipefail
tofu show -json "$plan" |
  jq -e --arg phase "$phase" --slurpfile routes "$PRIVATE/routes.json" -f "$guard" >/dev/null
```

4. Apply only the reviewed release plan with `tofu apply -parallelism=1 "$plan"`. Check the encrypted state and both records. Replan the imports, repeat the review, then apply that saved adoption plan serially. Never manage the same record from both roots. On interruption inspect the live IDs and both states before continuing.
5. Require both plans to show no changes, including a release plan without DNS credentials. Restore both encrypted states independently and check all IDs and HTTPS. Retire the repository token only after a successful production release. Keep the old encrypted snapshots for recovery.
