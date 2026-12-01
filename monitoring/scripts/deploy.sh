#!/usr/bin/env bash
# Deploys the monitoring configuration to Grafana Cloud, run by the owner from the project
# root (d012 D23, The monitoring deploys with one command): checks the commit, loads the
# secrets, saves the plan, shows its summary, asks, applies the saved plan and records the
# deployment as a Grafana annotation with the commit's SHA (ADR-0044, Deployments tagged
# with their commit by a deploy script per component).
# Exit 0: applied and recorded, or no change to apply (said, with no question).
# Exit 1: stopped (a missing tool, .env or Terraform state, uncommitted changes, a commit
# that is not the latest of main, an answer other than yes) or failed (the annotation's
# included).
#
# Never turn on command tracing (bash's xtrace option): it would print the secrets loaded from .env
# (d012 D24, Security of the deploy script).
set -euo pipefail

cd "$(dirname "$0")/../.."

for tool in git terraform jq curl; do
  command -v "$tool" > /dev/null || { echo "Stopped: $tool is not installed." >&2; exit 1; }
done

# 1. Commit: only committed code on the latest main reaches production
# (ADR-0044, Deployments tagged with their commit by a deploy script per component).
if [[ -n "$(git status --porcelain)" ]]; then
  echo "Stopped: the working tree has uncommitted changes." >&2
  exit 1
fi
git fetch --quiet origin main
sha="$(git rev-parse HEAD)"
if [[ "$sha" != "$(git rev-parse origin/main)" ]]; then
  echo "Stopped: HEAD ($sha) is not the latest commit of origin/main." >&2
  exit 1
fi

# 2. Secrets: exported for Terraform as TF_VAR_*; no value is ever printed.
if [[ ! -f .env ]]; then
  echo "Stopped: .env not found at the project root." >&2
  exit 1
fi
set -a
# shellcheck source=/dev/null
source .env
set +a

# 3. Plan: saved to a file that is deleted on every exit, since a plan can hold secrets.
plan_file="$(mktemp)"
trap 'rm -f "$plan_file"' EXIT
trap 'exit 1' INT TERM
# The state is local and ignored by Git (ADR-0051, Monitoring configuration as code): a
# folder without it, such as a new worktree, would plan to create every resource again.
if [[ ! -f monitoring/terraform.tfstate ]]; then
  echo "Stopped: monitoring/terraform.tfstate not found; deploy from the folder that holds the state." >&2
  exit 1
fi
echo "== terraform init"
# A new worktree, or a changed lock file, lacks the locked provider until it is initialised.
terraform -chdir=monitoring init -input=false -lockfile=readonly > /dev/null
echo "== terraform plan"
# The plan's text output is not shown: the summary below reads the saved plan instead.
terraform -chdir=monitoring plan -input=false -out="$plan_file" > /dev/null

# 4. Summary: read from Terraform's JSON interface, which is stable across versions.
plan_json="$(terraform -chdir=monitoring show -json "$plan_file")"
summary() {
  jq -r "$1" <<< "$plan_json"
}
# A move or an import with nothing else to do is a no-op that only an apply writes to the
# state, so it is a change too.
is_move='.previous_address != null'
is_import='.change.importing != null'
changes="[.resource_changes[]? | select((.change.actions != [\"no-op\"] and .change.actions != [\"read\"]) or $is_move or $is_import)]"
if [[ "$(summary "$changes | length")" == "0" ]]; then
  echo "No changes to apply."
  exit 0
fi
added="$(summary "$changes | map(select(.change.actions | index(\"create\"))) | length")"
changed="$(summary "$changes | map(select(.change.actions == [\"update\"])) | length")"
destroyed="$(summary "$changes | map(select(.change.actions | index(\"delete\"))) | length")"
echo "Plan: $added to add, $changed to change, $destroyed to destroy."
list() {
  local title="$1" filter="$2" addresses
  addresses="$(summary "$changes | map(select($filter)) | .[].address")"
  if [[ -n "$addresses" ]]; then
    echo "$title:"
    sed 's/^/  /' <<< "$addresses"
  fi
}
is_add='.change.actions == ["create"]'
is_change='.change.actions == ["update"]'
is_replace='.change.actions == ["delete","create"] or .change.actions == ["create","delete"]'
is_destroy='.change.actions == ["delete"]'
list "Add" "$is_add"
list "Change" "$is_change"
# Whatever no other list names, such as forget from a removed block, is still a change to
# confirm, so it is shown with its actions.
others="$(summary "$changes | map(select(($is_add or $is_change or $is_replace or $is_destroy or .change.actions == [\"no-op\"]) | not)) | .[] | \"\(.address) (\(.change.actions | join(\", \")))\"")"
if [[ -n "$others" ]]; then
  echo "Other:"
  sed 's/^/  /' <<< "$others"
fi
# A moved or imported resource is listed here even when another list names it too.
moves="$(summary "$changes | map(select($is_move)) | .[] | \"\(.previous_address) -> \(.address)\"")"
if [[ -n "$moves" ]]; then
  echo "Move:"
  sed 's/^/  /' <<< "$moves"
fi
list "Import" "$is_import"
# Destroys come last and apart, a replacement included, so none goes unnoticed.
list "Replace (destroy, then add)" "$is_replace"
list "Destroy" "$is_destroy"

# 5. Confirmation: only "yes", typed as is, goes on.
if [[ "$destroyed" != "0" ]]; then
  echo "WARNING: this plan destroys $destroyed resource(s)."
fi
read -r -p "Apply this plan? Type yes to apply: " answer
if [[ "$answer" != "yes" ]]; then
  echo "Stopped: nothing applied." >&2
  exit 1
fi

# 6. Apply: the saved plan only, so what is applied is what was confirmed.
echo "== terraform apply"
terraform -chdir=monitoring apply -input=false "$plan_file"

# 7. Record: a Grafana annotation tagged with the commit, since Grafana has no deployment
# tag (ADR-0044, Deployments tagged with their commit by a deploy script per component);
# it stays out of Terraform's state, so it adds no change to any plan.
# The token goes in a header read from a file descriptor, so it is not in curl's arguments.
echo "== deployment annotation"
body="$(jq -n --arg sha "$sha" '{tags: ["deployment", "monitoring"], text: $sha}')"
if ! curl --silent --show-error --fail --output /dev/null \
  --header @<(printf 'Authorization: Bearer %s\n' "$TF_VAR_grafana_auth") \
  --header 'Content-Type: application/json' \
  --data "$body" \
  "${TF_VAR_grafana_url%/}/api/annotations"; then
  echo "Failed: applied, but the deployment annotation was not recorded." >&2
  echo "Add it by hand in Grafana: tags deployment and monitoring, text $sha." >&2
  exit 1
fi
echo "Deployed $sha and recorded its annotation."
