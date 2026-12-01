#!/usr/bin/env bash
# Writes the catalog's events table, which the events_table local renders from the event
# registry, between the markers of docs/observability.md, so that the registry stays the
# events' only source (d012, Catalog checks). It can be run from any folder and reaches
# no service. Exit 0 when written, 1 on a failure.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
catalog="$root/docs/observability.md"
start='<!-- events:start -->'
end='<!-- events:end -->'

if ! grep -qxF "$start" "$catalog" || ! grep -qxF "$end" "$catalog"; then
  echo "render-events: $catalog has no $start and $end markers" >&2
  exit 1
fi

table="$(mktemp)"
output="$(mktemp)"
trap 'rm -f "$table" "$output"' EXIT

# The console needs the locked provider installed, which a new worktree lacks; with no
# backend, as check-monitoring.sh does, it reads no state.
terraform -chdir="$root/monitoring" init -backend=false -lockfile=readonly >/dev/null

# The console prints a string of several lines as a heredoc: its first and last lines are
# the delimiters, not the table.
echo 'local.events_table' | terraform -chdir="$root/monitoring" console | sed '1d;$d' >"$table"

# Blank lines around the table keep it a Markdown table between the two comments.
awk -v start="$start" -v end="$end" -v table="$table" '
  $0 == start { print; print ""; while ((getline line < table) > 0) print line; print ""; skip = 1; next }
  $0 == end { skip = 0 }
  !skip { print }
' "$catalog" >"$output"

cp "$output" "$catalog"
echo "render-events: wrote the events table in docs/observability.md"
