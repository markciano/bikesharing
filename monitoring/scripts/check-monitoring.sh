#!/usr/bin/env bash
# Every check of the monitoring configuration, as CI runs them: format, initialisation
# with the locked provider, validation and the tests against a mocked provider. It can be
# run from any folder. None of them reaches Grafana Cloud or needs a credential.
# A check that passes prints one line and one that fails prints what explains the failure,
# so a green run stays short to read, in a terminal, in CI or in an agent's context.
set -euo pipefail

cd "$(dirname "$0")/.."

tf=(terraform)

# Runs one check, printing one line when it passes and its whole output when it fails.
# Arguments: the check's name, then the command and its arguments.
step() {
  local name=$1 out
  shift
  if out=$("$@" 2>&1); then
    echo "== $name ok"
  else
    echo "== $name FAILED"
    printf '%s\n' "$out"
    exit 1
  fi
}

step fmt "${tf[@]}" fmt -check -recursive
step init "${tf[@]}" init -backend=false -lockfile=readonly -no-color
step validate "${tf[@]}" validate -no-color

# terraform test lists every file and run as it goes; on a pass only the summary matters,
# and on a failure the progress lines of what passed hide the failing runs and their errors.
if out=$("${tf[@]}" test -no-color 2>&1); then
  echo "== test ok: $(printf '%s\n' "$out" | grep -E '^Success!')"
else
  echo "== test FAILED"
  printf '%s\n' "$out" | grep -v -E '\.\.\. (pass|in progress|tearing down)$' || true
  exit 1
fi
