#!/usr/bin/env bash
# Serves the built page on this computer as it will be published, for the check before
# publishing: it builds the page, downloads the published data files into dist/, since
# only the pipeline writes them there, and starts `wrangler dev`, which applies the
# security headers. Runs from any folder.
#
# Its messages name the variables, never their values.
set -euo pipefail

cd "$(dirname "$0")/.."

DATA_FILES=(latest-station-count.json)

# Only this value of .env, read in a subshell, so that no secret of that file reaches
# the environment of the tools.
page_base_url="$(
  set +u
  if [[ -f ../.env ]]; then
    # Its output is discarded because an error in the file would print the line.
    source ../.env >/dev/null 2>&1
  fi
  printf '%s' "${PAGE_BASE_URL:-}"
)" || {
  echo "preview: .env could not be read" >&2
  exit 1
}

if [[ -z "$page_base_url" ]]; then
  echo "preview: PAGE_BASE_URL is missing: set it in the .env of the repository's root, as .env.example explains" >&2
  exit 1
fi

npx vite build

for data_file in "${DATA_FILES[@]}"; do
  # curl's own message is discarded because it names the server.
  if ! curl --fail --silent --location --max-time 30 \
    --output "dist/$data_file" "${page_base_url%/}/$data_file" 2>/dev/null; then
    echo "preview: $data_file could not be downloaded from PAGE_BASE_URL" >&2
    exit 1
  fi
done

exec npx wrangler dev
