#!/usr/bin/env bash
# Deploys the pipeline and the web page together: the page is built inside the
# pipeline's image, and each run publishes it with its new data. It is the only way to
# deploy them (d007 D6, Deployments tagged with their commit). Takes no arguments and
# runs from any folder.
#
#   1. Checks the page's settings (PAGE_*), from the environment or .env.
#   2. Checks that the working tree is clean and HEAD is origin/main, whose PR checks
#      already passed.
#   3. Deploys to Modal, tagged with the commit SHA.
#   4. Runs the pipeline once, which also publishes the page (smoke test).
#
# To undo a faulty deployment, merge a PR that reverts it and deploy again; never
# deploy an older commit.
set -euo pipefail

cd "$(dirname "$0")/.."

# Prints what stopped the deployment and leaves; nothing has been deployed yet.
refuse() {
  echo "error: refusing to deploy: $1" >&2
  if [[ -n ${2:-} ]]; then
    echo "$2" >&2
  fi
  exit 1
}

# Prints one variable of .env. The subshell keeps the file's secrets out of Modal, and
# errors are hidden because they could show a value.
read_from_env_file() (
  set +eu
  # shellcheck source=/dev/null
  source ../.env >/dev/null 2>&1
  printf '%s' "${!1:-}"
)

# Page settings: the environment wins over .env.
for name in PAGE_BASE_URL PAGE_AUTHOR_NAME PAGE_LINKEDIN_URL PAGE_GITHUB_URL PAGE_VISITS_TOKEN; do
  if [[ -z ${!name+set} && -f ../.env ]]; then
    printf -v "$name" '%s' "$(read_from_env_file "$name")"
  fi
  export "$name=${!name:-}"
done

# Messages name the variable, never its value. Same address rule as
# monitoring/variables.tf.
if [[ $PAGE_BASE_URL != https://* || $PAGE_BASE_URL == */ ]]; then
  refuse "PAGE_BASE_URL must start with https:// and have no trailing slash (see .env.example)."
fi
if [[ -z $PAGE_AUTHOR_NAME ]]; then
  refuse "PAGE_AUTHOR_NAME is empty; it goes in double quotes if it has spaces (see .env.example)."
fi
for name in PAGE_LINKEDIN_URL PAGE_GITHUB_URL; do
  if [[ ${!name} != https://* ]]; then
    refuse "$name must start with https:// (see .env.example)."
  fi
done
if [[ -z $PAGE_VISITS_TOKEN ]]; then
  echo "warning: PAGE_VISITS_TOKEN is empty: the page will count no visits." >&2
fi

# Commit to deploy: clean and on main.
git fetch --quiet origin main

status=$(git status --porcelain --untracked-files=all)
uncommitted=$(grep -v '^??' <<<"$status" || true)
untracked=$(grep '^??' <<<"$status" || true)
if [[ -n $uncommitted ]]; then
  refuse "the working tree has uncommitted changes:" "$uncommitted"
fi
if [[ -n $untracked ]]; then
  refuse "the working tree has untracked files:" "$untracked"
fi

sha=$(git rev-parse HEAD)
# The fetched tip, not the `origin/main` ref: a clone whose fetch refspec does not
# cover main, such as a single-branch checkout, would leave that ref stale.
main_sha=$(git rev-parse FETCH_HEAD)
if [[ $sha != "$main_sha" ]]; then
  refuse "HEAD ($sha) is not origin/main ($main_sha)."
fi

echo "== modal deploy ($sha)"
# `--locked` fails when `uv.lock` does not match `pyproject.toml`; the variable
# reaches only the build of the image, which stores it.
CODE_VERSION="$sha" uv run --locked --group platform modal deploy --tag "$sha" modal_app.py

echo "== smoke test"
uv run --locked --group platform python scripts/smoke_test.py
