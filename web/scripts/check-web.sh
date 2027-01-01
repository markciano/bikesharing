#!/usr/bin/env bash
# The web page's checks, fastest first, stopping at the first failure: types, unit
# and contract tests, build and browser tests. It is the check of the code steps and the command of the page's
# CI job. It installs nothing: `npm ci` and Playwright's Chromium come before.
# Runs from any folder.
set -euo pipefail

cd "$(dirname "$0")/.."

# Invented values, which take precedence over those of .env: the checks are the same
# in CI and on any computer, and no test report holds the real ones.
export PAGE_BASE_URL="https://page.example"
export PAGE_AUTHOR_NAME="Ada Example"
export PAGE_LINKEDIN_URL="https://www.linkedin.com/in/example"
export PAGE_GITHUB_URL="https://github.com/example/example"
export PAGE_VISITS_TOKEN="invented-token"

# Outside CI each tool prints only its warnings, errors and closing lines; in CI
# (`CI` set and not empty) every tool prints as usual (d017 D5, Minimal output
# locally, full output in CI). Expanded as `${flags[@]+"${flags[@]}"}` because bash
# before 4.4 treats an empty array as unset under `set -u`.
if [[ -n "${CI:-}" ]]; then
  vitest_quiet=()
  vite_quiet=()
  playwright_quiet=(--reporter=list)
else
  vitest_quiet=(--reporter=dot)
  vite_quiet=(--logLevel warn)
  playwright_quiet=(--reporter=dot)
fi

echo "== tsc"
npx tsc
echo "== vitest"
npm test ${vitest_quiet[@]+-- "${vitest_quiet[@]}"}
echo "== vite build"
npx vite build ${vite_quiet[@]+"${vite_quiet[@]}"}
echo "== playwright"
npx playwright test "${playwright_quiet[@]}"
