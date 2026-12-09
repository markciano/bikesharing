#!/usr/bin/env bash
# Deploy script of capture, the Worker `bikesharing-capture`. It takes no arguments and
# asks nothing, so the owner's machine and CI run it the same way (d013 D1, Deploy script
# verified by the first pass). Runs from any folder. So far it only runs the guards: it
# deploys nothing.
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
# Exit 1: refused.
#
# Never turn on bash's command tracing: it would print the credentials loaded from .env
# (d013 D4, Deployment security).
set -euo pipefail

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
