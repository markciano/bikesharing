#!/usr/bin/env bash
# Deploy script of capture, the Worker `bikesharing-capture`. It deploys the committed tip
# of main tagged with its commit, checks the first pass of the new version with the smoke
# test and rolls back when the check fails. It takes no arguments and asks nothing, so the
# owner's machine and CI run it the same way (d013 D1, Deploy script verified by the first
# pass). Runs from any folder.
#
# Configuration comes from the environment, after .env at the project root when it exists.
#
# Refuses, before anything is deployed, unless jq is installed and:
#   1. main can be fetched from origin;
#   2. the working tree is clean, untracked files included;
#   3. HEAD is the tip of main just fetched, so its PR's checks already passed;
#   4. the deployment token, the bronze read credential and the account ID are set;
#   5. the active deployment is a single version at 100% of traffic, the one a rollback
#      returns to. The locked dependencies are installed first, since reading it needs
#      wrangler.
# A guard that cannot be evaluated refuses too.
#
# When the smoke test fails, it rolls back only while the deployed version alone is
# active, and says it rolled back only once the previous version serves all traffic;
# otherwise it names what is active or prints how to roll back by hand. It prints how to
# roll back by hand too when wrangler deploy fails, its output holds no version ID, or the
# script is interrupted before the smoke test ends.
#
# Exit 0: deployed, and the smoke test passed.
# Exit 1: refused; npm ci or wrangler deploy failed; or the smoke test failed.
#
# Never turn on bash's command tracing: it would print the credentials loaded from .env
# (d013 D4, Deployment security).
set -euo pipefail
# No command may wait for an answer, such as wrangler confirming a deployment over changes
# made in the dashboard: from a terminal the script then behaves as it does in CI.
exec </dev/null

root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
cd "$root"

# Prints what stopped the deployment and leaves; nothing has been deployed yet.
refuse() {
  echo "error: refusing to deploy: $1" >&2
  if [[ -n ${2:-} ]]; then
    echo "$2" >&2
  fi
  exit 1
}

# Prints capture's active deployment, one "<version ID> at <percentage>%" line per
# version. Fails when wrangler does, or when its output does not hold at least one version
# ID, each with its percentage. Wrangler runs from capture/, where it finds the Worker's
# name in wrangler.jsonc.
active_deployment() {
  local json lines
  json=$(cd capture && npx --no wrangler deployments status --json) || return 1
  lines=$(jq -r '
    .versions[]
    | if (.version_id | type) == "string" and (.percentage | type) == "number"
      then "\(.version_id) at \(.percentage)%"
      else error("a version without its ID or percentage")
      end
  ' <<<"$json") || return 1
  [[ -n $lines ]] || return 1
  echo "$lines"
}

# Prints how to return capture to the version active before this deployment, and leaves.
fail_with_manual_rollback() {
  echo "To roll back to version $previous, the one active before this deployment, run from capture/:" >&2
  echo "  npx --no wrangler rollback $previous --yes" >&2
  exit 1
}

command -v jq >/dev/null || refuse "jq is not installed."

if [[ -f .env ]]; then
  set -a
  # shellcheck source=/dev/null
  source .env
  set +a
fi

# A failed fetch must stop here: FETCH_HEAD may be left over from an earlier one.
git fetch --quiet origin main || refuse "could not fetch main from origin."

status=$(git status --porcelain --untracked-files=all) ||
  refuse "could not read the working tree's status."
uncommitted=$(grep -v '^??' <<<"$status" || true)
untracked=$(grep '^??' <<<"$status" || true)
if [[ -n $uncommitted ]]; then
  refuse "the working tree has uncommitted changes:" "$uncommitted"
fi
if [[ -n $untracked ]]; then
  refuse "the working tree has untracked files:" "$untracked"
fi

sha=$(git rev-parse HEAD) || refuse "could not read HEAD."
# The fetched tip, not the `origin/main` ref: a clone whose fetch refspec does not
# cover main, such as a single-branch checkout, would leave that ref stale.
main_sha=$(git rev-parse FETCH_HEAD) || refuse "could not read the fetched main."
if [[ $sha != "$main_sha" ]]; then
  refuse "HEAD ($sha) is not origin/main ($main_sha)."
fi

for name in CLOUDFLARE_API_TOKEN CAPTURE_SMOKE_R2_ACCESS_KEY_ID \
  CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY CLOUDFLARE_ACCOUNT_ID; do
  [[ -n ${!name:-} ]] || refuse "$name is not set or is empty."
done

echo "== npm ci"
npm ci --prefix capture || refuse "npm ci failed."

deployment=$(active_deployment) || refuse "could not read capture's active deployment."
read -r previous _ <<<"$deployment"
if [[ $deployment != "$previous at 100%" ]]; then
  refuse "capture's active deployment is not a single version at 100%:" "$deployment"
fi
echo "== active version: $previous"

output=$(mktemp)
trap 'rm -f "$output"' EXIT

echo "== deploying $sha"
# From here on, a version this script has not checked may be active: whatever stops the
# script before the smoke test settles it says how to return to the previous version
# (d013 D1, Deploy script verified by the first pass).
trap 'echo "error: interrupted before the smoke test confirmed the deployment; capture may run a version this script did not check." >&2
  fail_with_manual_rollback' INT TERM
t0=$(date -u +%Y-%m-%dT%H:%M:%SZ)
# No flag but the tag and the message: every other setting comes from wrangler.jsonc, and
# the Worker's secrets stay as they are (d013 D3, A deployment changes only the code
# version).
# wrangler deploy may fail after the new version is already active, such as while it
# updates the cron triggers.
if ! (cd capture && WRANGLER_OUTPUT_FILE_PATH="$output" \
  npx --no wrangler deploy --tag "$sha" --message "capture/scripts/deploy.sh"); then
  echo "error: wrangler deploy failed; it may have deployed a version before failing." >&2
  fail_with_manual_rollback
fi
t1=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# Read from wrangler's JSON output, since its human-readable output is not a stable
# interface.
version=$(jq -r -s 'map(select(.type == "deploy"))[0].version_id // empty' "$output") || version=
if [[ -z $version ]]; then
  echo "error: could not read the deployed version's ID from wrangler's output; capture may run a version this script did not check." >&2
  fail_with_manual_rollback
fi
echo "== deployed version: $version"

echo "== smoke test"
if node capture/scripts/smoke-test.js --version "$version" --t0 "$t0" --t1 "$t1"; then
  echo "== deployed $sha as version $version"
  exit 0
fi

echo "error: the smoke test failed for version $version." >&2

# Rolls back only while the deployed version alone is active: another deployment made
# meanwhile is left in place, so one deployment never undoes another, and an active
# deployment that cannot be read is not rolled back blind (d013 D1, Deploy script
# verified by the first pass).
if ! deployment=$(active_deployment); then
  echo "error: could not check which version is active, so capture was not rolled back." >&2
  fail_with_manual_rollback
fi
if [[ $deployment != "$version at 100%" ]]; then
  echo "error: capture's active deployment is no longer version $version alone, so it was left in place:" >&2
  echo "$deployment" >&2
  exit 1
fi

echo "== rolling back to version $previous"
# Standard input from /dev/null, so no prompt can wait for an answer.
if (cd capture && npx --no wrangler rollback "$previous" --yes \
  --message "capture/scripts/deploy.sh: smoke test failed for $sha" </dev/null) &&
  deployment=$(active_deployment) && [[ $deployment == "$previous at 100%" ]]; then
  echo "error: rolled capture back to version $previous, which serves 100% of traffic." >&2
  exit 1
fi
# Said only once the previous version is seen serving all traffic, so the output never
# reports a rollback that did not happen.
echo "error: the rollback was not confirmed: capture still runs version $version." >&2
fail_with_manual_rollback
